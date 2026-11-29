#!/usr/bin/env bash
# ============================================================================
# build-lvgl.sh —— 编译 LVGL 仪表盘（静态链接，rootfs 里零依赖）
#
# 输入：app/lvgl/（应用源码 + lv_conf.h）、sources/lvgl-9.6.0/（LVGL 库）
# 输出：out/lvgl_demo
#
# 用法： bash tools/build-lvgl.sh [--clean]
# ============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_SRC="$ROOT/app/lvgl"
LVGL_LIB="$ROOT/sources/lvgl-9.6.0"
BUILD="$ROOT/build/lvgl-app"
OUT="$ROOT/out"
CROSS="${CROSS_COMPILE:-arm-linux-gnueabihf-}"
JOBS="${JOBS:-$(nproc)}"

log() { printf '\033[36m[lvgl]\033[0m %s\n' "$*"; }

[ -d "$LVGL_LIB" ] || { echo "找不到 $LVGL_LIB，先跑 tools/01-check-sources.sh"; exit 1; }
mkdir -p "$OUT"

if [ "${1:-}" = "--clean" ]; then log "清理 build/lvgl-app"; rm -rf "$BUILD"; fi
[ -d "$BUILD" ] || { mkdir -p "$BUILD"; cp -a "$APP_SRC/." "$BUILD/"; }
# 源码更新后重新同步（保留编译产物）
rsync -a --exclude='*.o' --exclude='lvgl_demo' "$APP_SRC/" "$BUILD/"

log "编译（LVGL 库路径 sources/lvgl-9.6.0，静态链接）"
make -C "$BUILD" -j"$JOBS" \
     LVGL_DIR="$LVGL_LIB" \
     CC="${CROSS}gcc" \
     STRIP="${CROSS}strip" \
     static

cp "$BUILD/lvgl_demo" "$OUT/lvgl_demo"
log "产物 out/lvgl_demo  $(stat -c %s "$OUT/lvgl_demo") 字节"

# 确认真的是静态
if command -v file >/dev/null 2>&1; then
  file "$OUT/lvgl_demo" | sed 's/^/    /'
fi
log "完成（rootfs 里不需要任何 .so）"
