#!/usr/bin/env bash
# ============================================================================
# build-rootfs.sh —— 编译 BusyBox 并组装根文件系统目录
#
# 输入：sources/busybox-1.38.0、board/busybox/busybox.config、board/rootfs/*
# 输出：build/rootfs/（完整目录树）、out/rootfs.tar.bz2
#
# 用法： bash tools/build-rootfs.sh [--clean]
# ============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/sources/busybox-1.38.0"
BOARD="$ROOT/board"
BUILD_SRC="$ROOT/build/busybox-src"
ROOTFS="$ROOT/build/rootfs"
OUT="$ROOT/out"
CROSS="${CROSS_COMPILE:-arm-linux-gnueabihf-}"
JOBS="${JOBS:-$(nproc)}"

log() { printf '\033[36m[rootfs]\033[0m %s\n' "$*"; }

[ -d "$SRC" ] || { echo "找不到 $SRC，先跑 tools/01-check-sources.sh"; exit 1; }
[ -f "$BOARD/busybox/busybox.config" ] || { echo "缺少 board/busybox/busybox.config"; exit 1; }

if [ "${1:-}" = "--clean" ]; then
  log "清理 build/busybox-src 与 build/rootfs"
  rm -rf "$BUILD_SRC" "$ROOTFS"
fi

# ---------------------------------------------------------------------------
# 1. 准备编译目录（复制一份源码，不动 sources/）
# ---------------------------------------------------------------------------
if [ ! -d "$BUILD_SRC" ]; then
  log "复制 BusyBox 源码到 build/busybox-src（约 30 MB）"
  cp -a "$SRC" "$BUILD_SRC"
fi

# ---------------------------------------------------------------------------
# 2. 配置（板级 static 配置，产物不依赖 glibc）
# ---------------------------------------------------------------------------
log "应用 busybox.config（CONFIG_STATIC=y，单文件静态可执行）"
cp "$BOARD/busybox/busybox.config" "$BUILD_SRC/.config"
yes "" | make -C "$BUILD_SRC" ARCH=arm CROSS_COMPILE="$CROSS" oldconfig >/dev/null 2>&1 || true

# ---------------------------------------------------------------------------
# 3. 编译 + 安装
# ---------------------------------------------------------------------------
log "编译 BusyBox（$JOBS 线程）"
make -C "$BUILD_SRC" ARCH=arm CROSS_COMPILE="$CROSS" -j"$JOBS" \
     HOSTCC=gcc CC="${CROSS}gcc" >"$ROOT/build/busybox-build.log" 2>&1 || {
       echo "BusyBox 编译失败，日志：build/busybox-build.log"; exit 1; }

log "安装到 build/rootfs"
rm -rf "$ROOTFS"
make -C "$BUILD_SRC" ARCH=arm CROSS_COMPILE="$CROSS" \
     CONFIG_PREFIX="$ROOTFS" install >>"$ROOT/build/busybox-build.log" 2>&1

# ---------------------------------------------------------------------------
# 4. 铺板级骨架（目录结构 + 启动脚本）
# ---------------------------------------------------------------------------
log "安装 rootfs 骨架（etc/inittab、etc/init.d/rcS、fstab、profile）"
mkdir -p "$ROOTFS"/{dev,proc,sys,tmp,run,root,home,boot,var/log,usr/bin,usr/lib,etc/init.d}
cp -a "$BOARD/rootfs/etc/." "$ROOTFS/etc/"
chmod +x "$ROOTFS/etc/init.d/rcS"

# udev 用不上的地方一律 mdev
ln -sf /bin/busybox "$ROOTFS/sbin/init" 2>/dev/null || true

# ---------------------------------------------------------------------------
# 5. 里面放什么：内核 + 设备树 + LVGL 应用
# ---------------------------------------------------------------------------
if [ -f "$OUT/zImage" ]; then
  cp "$OUT/zImage" "$ROOTFS/boot/zImage"
  log "放入 boot/zImage"
else
  log "警告：out/zImage 不存在，rootfs 里暂时没有内核（先跑 build-kernel.sh）"
fi

DTB=$(ls -1 "$OUT"/imx6ull-alientek-mini-*.dtb 2>/dev/null | head -1 || true)
if [ -n "$DTB" ]; then
  cp "$DTB" "$ROOTFS/boot/"
  log "放入 boot/$(basename "$DTB")"
fi

if [ -f "$OUT/lvgl_demo" ]; then
  cp "$OUT/lvgl_demo" "$ROOTFS/usr/bin/lvgl_demo"
  chmod +x "$ROOTFS/usr/bin/lvgl_demo"
  log "放入 usr/bin/lvgl_demo"
else
  log "警告：out/lvgl_demo 不存在（先跑 build-lvgl.sh）"
fi

# ---------------------------------------------------------------------------
# 6. 打包
# ---------------------------------------------------------------------------
log "打包 out/rootfs.tar.bz2"
tar -C "$ROOTFS" -cjf "$OUT/rootfs.tar.bz2" .
log "rootfs 目录大小：$(du -sh "$ROOTFS" | cut -f1)，压缩包 $(stat -c %s "$OUT/rootfs.tar.bz2") 字节"

# ---------------------------------------------------------------------------
# 7. 关键文件自检
# ---------------------------------------------------------------------------
# 注意：sbin/init 是指向 /bin/busybox 的**绝对符号链接**，
# 在宿主机上 [ -e ] 会跟随链接去找 /bin/busybox（宿主机的），必然不存在。
# 所以必须用 [ -e ] || [ -L ] 判断——链接本身存在就算对。
for f in bin/busybox sbin/init etc/inittab etc/init.d/rcS boot/zImage usr/bin/lvgl_demo; do
  if [ -e "$ROOTFS/$f" ] || [ -L "$ROOTFS/$f" ]; then
    printf '    \033[32m[ OK ]\033[0m /%s\n' "$f"
  else
    printf '    \033[31m[FAIL]\033[0m /%s 缺失\n' "$f"
  fi
done

log "完成"
