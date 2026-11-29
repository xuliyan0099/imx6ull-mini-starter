#!/usr/bin/env bash
# ============================================================================
# build-uboot.sh —— 编译 U-Boot（板级 defconfig + 全功能片段）
#
# 输入：sources/u-boot-2026.10、board/uboot/{mx6ull_alientek_mini_defconfig, uboot-fragment.cfg}
# 输出：out/u-boot-dtb.imx、out/uboot.config、out/uboot-cmd-list.txt
#
# 用法： bash tools/build-uboot.sh [--clean]
#        JOBS=8 bash tools/build-uboot.sh
# ============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/sources/u-boot-2026.10"
BOARD="$ROOT/board/uboot"
BD="$ROOT/build/uboot"
OUT="$ROOT/out"
CROSS="${CROSS_COMPILE:-arm-linux-gnueabihf-}"
JOBS="${JOBS:-$(nproc)}"
DEFCONFIG="mx6ull_alientek_mini_defconfig"
FRAG="$BOARD/uboot-fragment.cfg"

log()  { printf '\033[36m[uboot]\033[0m %s\n' "$*"; }
warn() { printf '\033[33m[uboot] %s\033[0m\n' "$*"; }
die()  { printf '\033[31m[uboot] %s\033[0m\n' "$*"; exit 1; }

[ -d "$SRC" ]           || die "找不到 $SRC，先跑 tools/01-check-sources.sh"
[ -f "$BOARD/$DEFCONFIG" ] || die "找不到 board/uboot/$DEFCONFIG"
[ -f "$FRAG" ]          || die "找不到 board/uboot/uboot-fragment.cfg"

if [ "${1:-}" = "--clean" ]; then
  log "清理 build/uboot"
  rm -rf "$BD"
fi
mkdir -p "$BD" "$OUT"

# 所有 make 都关掉 stdin：Kconfig 一旦进交互模式，没有 stdin 会死循环刷
# "Restart config..."，在 CI/后台容器里直接卡死。用 /dev/null + timeout 双保险。
KM() { timeout 300 make -C "$SRC" O="$BD" ARCH=arm CROSS_COMPILE="$CROSS" "$@" </dev/null; }

# ---------------------------------------------------------------------------
# 1. 板级 defconfig 就位
# ---------------------------------------------------------------------------
log "步骤 1/5 安装板级 defconfig"
cp "$BOARD/$DEFCONFIG" "$SRC/configs/$DEFCONFIG"

# 0001 是板级移植提交（dts + defconfig + soc.c），sources/ 里已经是打过的状态，仅留档
if [ -f "$BOARD/0001-mx6ull-alientek-mini-port.patch" ]; then
  log "         0001 板级移植补丁已在源码树内（commit d0d39264），跳过"
fi

# 0002 是 LCDIF 基址映射。上游 mx6ullevk.h 没给 MXS_LCDIF_BASE，
# 一旦打开 CONFIG_VIDEO_MXS，drivers/video/mxsfb.c 就报 undeclared。
# 这里幂等打补丁：已经打过的（文件里能搜到宏）直接跳过。
P2="$BOARD/0002-uboot-lcdif-base.patch"
if [ -f "$P2" ]; then
  if grep -q 'MXS_LCDIF_BASE' "$SRC/include/configs/mx6ullevk.h"; then
    log "         0002 LCDIF 补丁已在源码树内，跳过"
  else
    log "         应用 0002 LCDIF 基址补丁"
    ( cd "$SRC" && patch -p1 -N -s < "$P2" ) || die "0002 补丁应用失败（源码树可能被改过）"
  fi
fi

# ---------------------------------------------------------------------------
# 2. 生成基础配置
# ---------------------------------------------------------------------------
log "步骤 2/5 生成基础 defconfig"
KM "$DEFCONFIG" >/dev/null

# ---------------------------------------------------------------------------
# 3. 合并全功能片段
# ---------------------------------------------------------------------------
log "步骤 3/5 叠加 uboot-fragment.cfg（全功能）"
"$SRC/scripts/kconfig/merge_config.sh" -m -O "$BD" "$BD/.config" "$FRAG" \
    >"$BD/merge.log" 2>&1 || die "merge_config 失败，看 $BD/merge.log"

# 片段格式的第一道闸：值后面带注释会被整串当成值
if grep -q 'invalid for' "$BD/merge.log"; then
  warn "片段里有非法的值（多半是值后面跟了注释，merge_config 不认）："
  grep 'invalid for' "$BD/merge.log" | sed 's/^/    /'
  die "请把注释挪到单独一行，只留 CONFIG_X=Y"
fi

if grep -qi 'not in Kconfig' "$BD/merge.log"; then
  warn "以下项目在当前 Kconfig 里不存在（拼写或版本差异），将被忽略："
  grep -i 'not in Kconfig' "$BD/merge.log" | sed 's/^/    /'
fi

log "步骤 4/5 olddefconfig 收敛依赖（非交互）"
KM olddefconfig >/dev/null || die "olddefconfig 失败"

# 二次校验：olddefconfig 之后仍有非法值说明 .config 已经脏了
if grep -q 'invalid for' "$BD/.config" 2>/dev/null; then
  die ".config 里仍有非法值，先 make clean 再重来"
fi

# ---------------------------------------------------------------------------
# 4. 编译
# ---------------------------------------------------------------------------
log "步骤 5/5 编译（$JOBS 线程）"
KM -j"$JOBS"

# ---------------------------------------------------------------------------
# 5. 产物与自检
# ---------------------------------------------------------------------------
[ -f "$BD/u-boot-dtb.imx" ] || die "编译结束但没有 u-boot-dtb.imx，检查上面的日志"
cp "$BD/u-boot-dtb.imx" "$OUT/"
cp "$BD/.config"        "$OUT/uboot.config"

SIZE=$(stat -c '%s' "$OUT/u-boot-dtb.imx")
log "产物 out/u-boot-dtb.imx  ${SIZE} 字节（$((SIZE / 1024)) KB）"
log "配置快照 out/uboot.config"

# i.MX6ULL Boot ROM 只从 1024 偏移读，且镜像必须 < 4 MiB
[ "$SIZE" -le 4194304 ] || die "超过 4 MiB 上限，Boot ROM 会拒绝加载"

# 命令清单
grep -E '^CONFIG_CMD_[A-Z0-9_]+=y' "$BD/.config" \
  | sed 's/^CONFIG_CMD_//; s/=y$//' | sort > "$OUT/uboot-cmd-list.txt"
log "命令开关 $(wc -l < "$OUT/uboot-cmd-list.txt") 个 → out/uboot-cmd-list.txt"

# ---------------------------------------------------------------------------
# 6. 片段生效性核对：逐条比对最终 .config
#    这一节是"全功能"这个词的唯一证据。片段里写了但没生效的，
#    要么 depends on 不满足，要么跟别的选项互斥，必须报出来。
# ---------------------------------------------------------------------------
log "核对片段生效情况"
NOTAPPLIED=0
TOTAL=0
while IFS= read -r line; do
  case "$line" in
    '# CONFIG_'*' is not set')
      TOTAL=$((TOTAL + 1))
      sym="${line#\# }"; sym="${sym%% *}"
      if grep -q "^${sym}=y$" "$BD/.config"; then
        printf '    ✗ %s  期望关闭，实际是 y\n' "$sym"; NOTAPPLIED=$((NOTAPPLIED + 1))
      fi
      ;;
    CONFIG_*=*)
      TOTAL=$((TOTAL + 1))
      sym="${line%%=*}"; want="${line#*=}"
      got=$(grep -m1 "^${sym}=" "$BD/.config" | cut -d= -f2- || true)
      if [ "$got" != "$want" ]; then
        printf '    ✗ %s  期望=%s 实际=%s\n' "$sym" "$want" "${got:-<未设置>}"
        NOTAPPLIED=$((NOTAPPLIED + 1))
      fi
      ;;
  esac
done < "$FRAG"

if [ "$NOTAPPLIED" -eq 0 ]; then
  log "片段 $TOTAL 条全部生效"
else
  warn "片段 $TOTAL 条，其中 $NOTAPPLIED 条未生效（见上）。常见原因："
  warn "  · depends on 不满足 —— 需要先把上层开关打开"
  warn "  · 与别的选项互斥 —— 例如 CI_UDC 与 DM_USB_GADGET 只能留一个"
fi

log "完成。下一步：bash tools/build-kernel.sh"
