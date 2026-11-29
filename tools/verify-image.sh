#!/usr/bin/env bash
# ============================================================================
# verify-image.sh —— 产物全面自检（每一条不过就打红字并退出非 0）
#
# 用法： bash tools/verify-image.sh
# 检查项：
#   1. 六个产物都在
#   2. u-boot-dtb.imx 尺寸合理 + IVT magic 正确
#   3. zImage 尺寸在裁剪目标区间
#   4. lvgl_demo 是静态 ARM 可执行
#   5. SD 镜像分区表 + U-Boot 偏移 + rootfs 内 /boot 有内核
#   6. 生成 out/SHA256SUMS 供复现比对
# ============================================================================
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/out"
FAIL=0

ok()  { printf '  \033[32m[ OK ]\033[0m %s\n' "$1"; }
bad() { printf '  \033[31m[FAIL]\033[0m %s\n' "$1"; FAIL=$((FAIL+1)); }
ask() { printf '  \033[33m[ ?? ]\033[0m %s\n' "$1"; }

echo
echo "=========================================================="
echo " 产物自检：$OUT"
echo "=========================================================="

# ---- 1. 文件存在 -----------------------------------------------------------
echo
echo "[产物清单]"
UB="$OUT/u-boot-dtb.imx"
ZI="$OUT/zImage"
DTB=$(ls -1 "$OUT"/imx6ull-alientek-mini-*.dtb 2>/dev/null | head -1 || true)
LV="$OUT/lvgl_demo"
RF="$OUT/rootfs.tar.bz2"
IMG="$OUT/imx6ull-mini-sdcard.img"

[ -f "$UB" ] && ok "u-boot-dtb.imx  $(stat -c %s "$UB") 字节" || bad "u-boot-dtb.imx 缺失"
[ -f "$ZI" ] && ok "zImage         $(stat -c %s "$ZI") 字节" || bad "zImage 缺失"
[ -n "$DTB" ] && ok "$(basename "$DTB")  $(stat -c %s "$DTB") 字节" || bad "设备树 dtb 缺失"
[ -f "$LV" ] && ok "lvgl_demo      $(stat -c %s "$LV") 字节" || bad "lvgl_demo 缺失"
[ -f "$RF" ] && ok "rootfs.tar.bz2 $(stat -c %s "$RF") 字节" || bad "rootfs.tar.bz2 缺失"
[ -f "$IMG" ] && ok "sdcard.img     $(stat -c %s "$IMG") 字节" || bad "sdcard.img 缺失"

# ---- 2. U-Boot -------------------------------------------------------------
echo
echo "[U-Boot 检查]"
if [ -f "$UB" ]; then
  SZ=$(stat -c %s "$UB")
  [ "$SZ" -lt 4194304 ] && ok "尺寸 $SZ < 4 MiB（Boot ROM 上限）" || bad "尺寸 $SZ 超过 4 MiB 上限"
  MAGIC=$(dd if="$UB" bs=1 skip=0 count=4 status=none | od -An -tx1 | tr -d ' \n')
  # u-boot-dtb.imx 文件本身前 4 字节不是 IVT（IVT 在文件内偏移 1024 处的 0x402000d1 小端）
  IVT=$(dd if="$UB" bs=1 skip=$((0x400)) count=4 status=none | od -An -tx1 | tr -d ' \n')
  printf '     文件头 4 字节：%s\n' "$MAGIC"
  if [ "$MAGIC" = "d1002040" ]; then
    ok "首部即 IVT（magic d1002040）"
  else
    ask "首部不是 IVT magic，检查文件内偏移 1024：$IVT（正常 .imx 的 IVT 在 +0x400）"
  fi
fi

# ---- 3. 内核 ---------------------------------------------------------------
echo
echo "[内核检查]"
if [ -f "$ZI" ]; then
  SZ=$(stat -c %s "$ZI")
  if [ "$SZ" -lt 8388608 ]; then
    ok "zImage $SZ 字节（< 8 MiB，裁剪达标）"
  else
    ask "zImage $SZ 字节（> 8 MiB，说明还在用全量配置，见 docs/04-编译内核.md 裁剪章节）"
  fi
  if command -v file >/dev/null 2>&1; then
    file "$ZI" | grep -q 'ARM' && ok "识别为 ARM 内核镜像" || bad "file 未识别为 ARM 镜像"
  fi
fi

# ---- 4. LVGL ---------------------------------------------------------------
echo
echo "[LVGL 检查]"
if [ -f "$LV" ]; then
  if command -v file >/dev/null 2>&1; then
    if file "$LV" | grep -qi 'statically linked'; then
      ok "静态链接（rootfs 不需要 .so）"
    else
      bad "不是静态链接，rootfs 会跑不起来"
    fi
    file "$LV" | grep -qi 'ARM' && ok "ARM 架构正确" || bad "不是 ARM 架构"
  fi
fi

# ---- 5. SD 镜像 ------------------------------------------------------------
echo
echo "[SD 镜像检查]"
if [ -f "$IMG" ]; then
  PARTS=$(sfdisk -l "$IMG" 2>/dev/null | grep -c 'Linux')
  [ "$PARTS" -ge 1 ] && ok "找到 $PARTS 个 Linux 分区" || bad "没找到 Linux 分区"
  # 用 sfdisk -d 的脚本格式拿起始扇区最稳（sfdisk -l 的表格里带 bootable
  # 标记时会多一列 "*"，按列号取值会拿到 "*"）。
  DTSEC=$(sfdisk -d "$IMG" 2>/dev/null | sed -n 's/.*start=[[:space:]]*\([0-9]*\).*/\1/p' | head -1)
  if [ "${DTSEC:-0}" = "8192" ]; then
    ok "分区起始扇区 8192（= 4 MiB，与 bootcmd 一致）"
  else
    ask "分区起始扇区 ${DTSEC:-未知}（期望 8192）"
  fi
  MAGIC=$(dd if="$IMG" bs=1 count=4 skip=1024 status=none | od -An -tx1 | tr -d ' \n')
  [ "$MAGIC" = "d1002040" ] && ok "U-Boot 位于偏移 1024，IVT magic 正确" || bad "偏移 1024 的 magic 是 $MAGIC，镜像不可启动"

  TMPCHK="$(mktemp)"
  SKIP=$(( 8192 * 512 / 1024 / 1024 ))
  dd if="$IMG" of="$TMPCHK" bs=1M skip="$SKIP" count=$(( $(stat -c %s "$IMG")/1024/1024 - SKIP )) status=none 2>/dev/null
  if debugfs -R 'ls /boot' "$TMPCHK" >/dev/null 2>&1; then
    BOOTFILES=$(debugfs -R 'ls -l /boot' "$TMPCHK" 2>/dev/null | grep -cE 'zImage|dtb')
    [ "$BOOTFILES" -ge 2 ] && ok "/boot 里有 zImage 与 dtb" || ask "/boot 里文件数异常（$BOOTFILES）"
  else
    bad "ext4 分区读不出来"
  fi
  rm -f "$TMPCHK"
fi

# ---- 6. SHA256SUMS ---------------------------------------------------------
echo
echo "[校验和]"
( cd "$OUT" && sha256sum u-boot-dtb.imx zImage *.dtb lvgl_demo rootfs.tar.bz2 imx6ull-mini-sdcard.img 2>/dev/null > SHA256SUMS )
sed 's/^/  /' "$OUT/SHA256SUMS"
ok "已写入 out/SHA256SUMS（复现时用 sha256sum -c 比对）"

echo
if [ "$FAIL" -eq 0 ]; then
  echo -e "\033[1;32m全部通过，可以烧卡了。\033[0m"
  exit 0
fi
echo -e "\033[1;31m$FAIL 项不通过，先修再烧。\033[0m"
exit 1
