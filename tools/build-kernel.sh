#!/usr/bin/env bash
# ============================================================================
# build-kernel.sh —— 编译内核（zImage + 单板 dtb）
#
# 输入：
#   sources/linux-7.3.6
#   board/linux/kernel.config      完整起点配置（从板上跑通的配置导出的全量 8073 行）
#   board/linux/trim-disabled.cfg  裁剪清单（只写"关掉什么、为什么"）
#   board/linux/imx6ull-alientek-mini-4.3.dts  板级设备树
#
# 输出：out/zImage、out/imx6ull-alientek-mini-4.3.dtb、out/kernel.config
#
# 用法： bash tools/build-kernel.sh [--clean] [--menuconfig]
# ============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/sources/linux-7.3.6"
BOARD="$ROOT/board/linux"
BD="$ROOT/build/linux"
OUT="$ROOT/out"
CROSS="${CROSS_COMPILE:-arm-linux-gnueabihf-}"
JOBS="${JOBS:-$(nproc)}"
DTS_NAME="imx6ull-alientek-mini-4.3"
DTS_DIR="arch/arm/boot/dts/nxp/imx"
# dtb 的 make 目标要相对 arch/arm/boot/dts，写成全路径会报
# "No rule to make target arch/arm/boot/dts/arch/arm/boot/dts/..."
DTS_TARGET="nxp/imx/$DTS_NAME.dtb"
TRIM="$BOARD/trim-disabled.cfg"
BASE="$BOARD/kernel.config"
DEFCONFIG="$BOARD/imx6ull_mini_defconfig"

log()  { printf '\033[36m[kernel]\033[0m %s\n' "$*"; }
warn() { printf '\033[33m[kernel] %s\033[0m\n' "$*"; }
die()  { printf '\033[31m[kernel] %s\033[0m\n' "$*"; exit 1; }

[ -d "$SRC" ] || die "找不到 $SRC，先跑 tools/01-check-sources.sh"

ARGS="${*:-}"
if [[ "$ARGS" == *"--clean"* ]]; then log "清理 build/linux"; rm -rf "$BD"; fi
mkdir -p "$BD" "$OUT"

KM() { timeout 600 make -C "$SRC" O="$BD" ARCH=arm CROSS_COMPILE="$CROSS" "$@" </dev/null; }

# ---------------------------------------------------------------------------
# 1. 设备树就位（board/ 里的是可编辑副本）
# ---------------------------------------------------------------------------
log "步骤 1/5 安装板级 dts：$DTS_DIR/$DTS_NAME.dts"
mkdir -p "$SRC/$DTS_DIR"
cp "$BOARD/$DTS_NAME.dts" "$SRC/$DTS_DIR/$DTS_NAME.dts"

# ---------------------------------------------------------------------------
# 2. 起始配置
#   优先用已经 savedefconfig 过的 imx6ull_mini_defconfig（更干净）；
#   没有就用全量 kernel.config 打底。
# ---------------------------------------------------------------------------
if [ -f "$DEFCONFIG" ]; then
  log "步骤 2/5 使用 board/linux/imx6ull_mini_defconfig（savedefconfig 精简版）"
  mkdir -p "$SRC/arch/arm/configs"
  cp "$DEFCONFIG" "$SRC/arch/arm/configs/imx6ull_mini_defconfig"
  KM imx6ull_mini_defconfig >/dev/null
else
  log "步骤 2/5 使用 board/linux/kernel.config 打底（$(grep -c '^CONFIG_' "$BASE") 项）"
  cp "$BASE" "$BD/.config"
fi

# ---------------------------------------------------------------------------
# 3. 叠加裁剪清单
# ---------------------------------------------------------------------------
if [ -f "$TRIM" ]; then
  log "步骤 3/5 叠加裁剪清单 trim-disabled.cfg"
  "$SRC/scripts/kconfig/merge_config.sh" -m -O "$BD" "$BD/.config" "$TRIM" \
      >"$BD/merge.log" 2>&1 || die "merge_config 失败，看 $BD/merge.log"
  if grep -qi 'not in Kconfig' "$BD/merge.log"; then
    warn "以下裁剪项在当前内核里不存在（拼写/版本差异），已忽略："
    grep -i 'not in Kconfig' "$BD/merge.log" | sed 's/^/    /'
  fi
else
  log "步骤 3/5 无 trim-disabled.cfg，按原样编译"
fi

log "步骤 4/5 olddefconfig 收敛依赖"
KM olddefconfig >/dev/null || die "olddefconfig 失败"

if [[ "$ARGS" == *"--menuconfig"* ]]; then
  log "打开 menuconfig —— 改完请把结果存回 board/linux/，别只改 build/"
  KM menuconfig || true
  KM olddefconfig >/dev/null
fi

# ---------------------------------------------------------------------------
# 4. 编译（只编这一块板子的 dtb，不陪跑其余几百个）
# ---------------------------------------------------------------------------
log "步骤 5/5 编译 zImage + $DTS_NAME.dtb（$JOBS 线程）"
KM -j"$JOBS" zImage "$DTS_TARGET"

# ---------------------------------------------------------------------------
# 5. 产物与统计
# ---------------------------------------------------------------------------
[ -f "$BD/arch/arm/boot/zImage" ] || die "没生成 zImage"
cp "$BD/arch/arm/boot/zImage"                     "$OUT/"
cp "$BD/$DTS_DIR/$DTS_NAME.dtb"                   "$OUT/"
cp "$BD/.config"                                  "$OUT/kernel.config"
KM savedefconfig >/dev/null 2>&1 || true
[ -f "$BD/defconfig" ] && cp "$BD/defconfig" "$OUT/kernel.savedefconfig"

ZSZ=$(stat -c %s "$OUT/zImage")
DSZ=$(stat -c %s "$OUT/$DTS_NAME.dtb")
CFG=$(grep -c '^CONFIG_' "$OUT/kernel.config")
DEF=$( [ -f "$OUT/kernel.savedefconfig" ] && wc -l < "$OUT/kernel.savedefconfig" || echo 0 )

log "产物："
printf '    out/zImage                             %9s 字节（%s MB）\n' "$ZSZ" "$(awk "BEGIN{printf \"%.2f\", $ZSZ/1048576}")"
printf '    out/%s.dtb  %9s 字节\n' "$DTS_NAME" "$DSZ"
printf '    生效配置 %s 项；savedefconfig %s 行\n' "$CFG" "$DEF"

if [ "$ZSZ" -gt 8388608 ]; then
  warn "zImage 超过 8 MB，说明 trim-disabled.cfg 还有漏网的大家伙"
fi

log "完成"
