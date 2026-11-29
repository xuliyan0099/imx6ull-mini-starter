#!/usr/bin/env bash
# ============================================================================
# make-sdcard.sh —— 把四层产物拼成一张可直接烧写的 SD 卡整盘镜像
#
# 输入：out/u-boot-dtb.imx、build/rootfs/（里面已有 boot/zImage、dtb、lvgl_demo）
# 输出：out/imx6ull-mini-sdcard.img（默认 256 MiB）+ .sha256
#
# 布局（与 U-Boot 的 bootcmd 对齐）：
#   扇区 0        MBR（一个 Linux 分区，起始 4 MiB，可启动标记）
#   偏移 1024     u-boot-dtb.imx（i.MX6ULL Boot ROM 从这读 IVT 头）
#   偏移 4 MiB    ext4 根分区（/boot 里放 zImage + dtb）
#
# 用法： bash tools/make-sdcard.sh [--size 256]
# ============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${IM6_OUT:-$ROOT/out}"
ROOTFS="$ROOT/build/rootfs"
IMG="${IM6_IMG:-$OUT/imx6ull-mini-sdcard.img}"
MIN_MB="${IM6_IMG_MB:-256}"
START_MB=4
UBOOT="$OUT/u-boot-dtb.imx"
ROOTFS_EXT4="$ROOT/build/rootfs.ext4"

log() { printf '\033[36m[img]\033[0m %s\n' "$*"; }

for t in dd truncate sfdisk mke2fs debugfs sha256sum; do
  command -v "$t" >/dev/null || { echo "缺少工具：$t（apt install e2fsprogs fdisk coreutils）"; exit 1; }
done
[ -f "$UBOOT" ]  || { echo "缺少 $UBOOT，先跑 tools/build-uboot.sh"; exit 1; }
[ -d "$ROOTFS" ] || { echo "缺少 $ROOTFS，先跑 tools/build-rootfs.sh"; exit 1; }
[ -f "$ROOTFS/boot/zImage" ] || { echo "rootfs 里没有 boot/zImage，内核没编？"; exit 1; }

mkdir -p "$OUT"

# ---------------------------------------------------------------------------
# 1. 生成 ext4 根分区（-d 直接灌目录，不需要 root、不需要 loop 设备）
# ---------------------------------------------------------------------------
ROOTFS_MB=$(( ($(du -sb "$ROOTFS" | cut -f1) + 1024*1024 - 1) / (1024*1024) + 16 ))
log "rootfs 内容约 ${ROOTFS_MB} MiB，生成 ext4（-d 直灌）"
rm -f "$ROOTFS_EXT4"
mke2fs -q -t ext4 -d "$ROOTFS" -b 4096 -L imx6ull-mini -O ^64bit "$ROOTFS_EXT4" "${ROOTFS_MB}M"

# ---------------------------------------------------------------------------
# 2. 拼整盘
# ---------------------------------------------------------------------------
SIZE_MB=$(( START_MB + ROOTFS_MB + 8 ))
[ "$SIZE_MB" -lt "$MIN_MB" ] && SIZE_MB="$MIN_MB"
log "整盘大小 ${SIZE_MB} MiB"

rm -f "$IMG"
truncate -s "${SIZE_MB}M" "$IMG"
PART_SEC=$(( (SIZE_MB - START_MB) * 1024 * 1024 / 512 ))
sfdisk --quiet "$IMG" >/dev/null <<EOF
label: dos
label-id: 0x1a6b0001
start=8192, size=$PART_SEC, type=83, bootable
EOF

log "写入 U-Boot 到偏移 1024"
dd if="$UBOOT" of="$IMG" bs=1024 seek=1 conv=notrunc status=none

log "写入 ext4 rootfs 到偏移 ${START_MB} MiB"
dd if="$ROOTFS_EXT4" of="$IMG" bs=1M seek="$START_MB" conv=notrunc status=none

# ---------------------------------------------------------------------------
# 3. 自检
# ---------------------------------------------------------------------------
echo
echo "== 自检 =="
sfdisk -l "$IMG" 2>/dev/null | sed -n '1,8p' | sed 's/^/  /'
MAGIC=$(dd if="$IMG" bs=1 count=4 skip=1024 status=none | od -An -tx1 | tr -d ' \n')
printf '  偏移 1024 的 IVT magic：%s（期望 d1002040）\n' "$MAGIC"
[ "$MAGIC" = "d1002040" ] || { echo "!! U-Boot 头部不对，镜像不可用"; exit 1; }

TMPCHK="$(mktemp)"
dd if="$IMG" of="$TMPCHK" bs=1M skip="$START_MB" count="$ROOTFS_MB" status=none
echo "  分区 1 / ："; debugfs -R 'ls -l /' "$TMPCHK" 2>/dev/null | sed -n '2,12p' | sed 's/^/    /'
echo "  分区 1 /boot："; debugfs -R 'ls -l /boot' "$TMPCHK" 2>/dev/null | sed -n '2,8p' | sed 's/^/    /'
rm -f "$TMPCHK"

sha256sum "$IMG" > "$IMG.sha256"
echo
ls -l "$IMG"
cat "$IMG.sha256"
log "完成。烧写方法见 docs/07-烧写SD卡.md"
