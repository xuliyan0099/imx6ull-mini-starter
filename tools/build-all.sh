#!/usr/bin/env bash
# ============================================================================
# build-all.sh —— 一条命令走完全流程
#
#   U-Boot → 内核 → LVGL → rootfs → SD 整盘镜像 → 自检
#
# 用法：
#   bash tools/build-all.sh               # 增量构建（已编过的跳过）
#   bash tools/build-all.sh --clean       # 全部清空重编
#   bash tools/build-all.sh --skip-check  # 跳过环境自检
#
# 环境变量：
#   CROSS_COMPILE=arm-linux-gnueabihf-   交叉前缀
#   JOBS=$(nproc)                        并行度
#   IM6_IMG_MB=256                       整盘镜像大小
# ============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLEAN=""
SKIP_CHECK=""
for a in "$@"; do
  case "$a" in
    --clean) CLEAN="--clean" ;;
    --skip-check) SKIP_CHECK="1" ;;
    *) echo "未知参数：$a"; exit 2 ;;
  esac
done

STEP=0
TOTAL=6
step() { STEP=$((STEP+1)); printf '\n\033[1;35m=== [%d/%d] %s ===\033[0m\n' "$STEP" "$TOTAL" "$*"; }

T0=$(date +%s)

if [ -z "$SKIP_CHECK" ]; then
  step "环境自检"
  bash "$ROOT/tools/00-check-env.sh" || { echo "环境有缺失，按提示装好再来（或加 --skip-check 强行继续）"; exit 1; }
else
  STEP=$((STEP+1)); echo "  跳过环境自检"
fi

step "源码完整性"
bash "$ROOT/tools/01-check-sources.sh" || exit 1

step "U-Boot"
bash "$ROOT/tools/build-uboot.sh" $CLEAN

step "内核"
bash "$ROOT/tools/build-kernel.sh" $CLEAN

step "LVGL 应用"
bash "$ROOT/tools/build-lvgl.sh" $CLEAN

step "BusyBox + rootfs"
bash "$ROOT/tools/build-rootfs.sh" $CLEAN

step "SD 整盘镜像"
bash "$ROOT/tools/make-sdcard.sh"

T1=$(date +%s)
echo
printf '\033[1;32m全流程完成，用时 %d 分 %d 秒\033[0m\n' $(( (T1-T0)/60 )) $(( (T1-T0)%60 ))
echo
ls -lh "$ROOT/out/"
echo
echo "下一步：docs/07-烧写SD卡.md 把它烧进 SD 卡"
