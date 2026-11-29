#!/usr/bin/env bash
# ============================================================================
# 01-check-sources.sh —— 校验 sources/ 四棵源码树完整且版本正确
#
# 用法：  bash tools/01-check-sources.sh
# 特点：  纯本地读取，不联网、不解压、不写任何文件
# 退出码：0 = 全部正确；1 = 有缺失或版本不符
# ============================================================================
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/sources"
FAIL=0

ok()  { printf '  \033[32m[ OK ]\033[0m %s\n' "$1"; }
bad() { printf '  \033[31m[FAIL]\033[0m %s\n' "$1"; FAIL=$((FAIL+1)); }

expect_file() {  # expect_file <路径> <说明>
  if [ -f "$1" ]; then ok "$2"; else bad "$2（缺少 $(basename "$1")）"; fi
}

expect_line() {  # expect_line <文件> <正则> <说明>
  if [ -f "$1" ] && grep -qE "$2" "$1"; then ok "$3"; else bad "$3"; fi
}

echo
echo "=========================================================="
echo " sources/ 完整性校验"
echo "=========================================================="

# ---- U-Boot ---------------------------------------------------------------
echo
echo "[U-Boot 2026.10]"
expect_file "$SRC/u-boot-2026.10/Makefile"                       "顶层 Makefile"
expect_file "$SRC/u-boot-2026.10/configs/mx6ull_alientek_mini_defconfig" "板级 defconfig"
expect_file "$SRC/u-boot-2026.10/arch/arm/mach-imx/mx6/clock.c"    "i.MX6 时钟初始化（mach-imx/mx6）"
expect_line "$SRC/u-boot-2026.10/Makefile" 'VERSION\s*=\s*2026'  "版本 = 2026"
expect_line "$SRC/u-boot-2026.10/Makefile" 'PATCHLEVEL\s*=\s*10' "版本补丁号 = 10"

# ---- Linux ----------------------------------------------------------------
echo
echo "[Linux 7.3.6]"
expect_file "$SRC/linux-7.3.6/Makefile"                          "顶层 Makefile"
expect_file "$SRC/linux-7.3.6/arch/arm/kernel/head.S"            "ARM 启动代码"
expect_file "$SRC/linux-7.3.6/drivers/net/ethernet/freescale/fec_main.c" "FEC 网卡驱动"
expect_file "$SRC/linux-7.3.6/drivers/gpu/drm/mxsfb/mxsfb_drv.c" "LCDIF(DRM mxsfb) 驱动"
expect_line "$SRC/linux-7.3.6/Makefile" 'VERSION\s*=\s*7'        "版本 = 7"
expect_line "$SRC/linux-7.3.6/Makefile" 'PATCHLEVEL\s*=\s*3'     "补丁层 = 3"
expect_line "$SRC/linux-7.3.6/Makefile" 'SUBLEVEL\s*=\s*6'       "次版本 = 6"

# ---- BusyBox --------------------------------------------------------------
echo
echo "[BusyBox 1.38.0]"
expect_file "$SRC/busybox-1.38.0/Makefile"                       "顶层 Makefile"
expect_file "$SRC/busybox-1.38.0/networking/telnetd.c"           "networking 源码"
expect_line "$SRC/busybox-1.38.0/Makefile" 'VERSION\s*=\s*1'      "版本 = 1"
expect_line "$SRC/busybox-1.38.0/Makefile" 'PATCHLEVEL\s*=\s*38'  "补丁层 = 38"
expect_line "$SRC/busybox-1.38.0/Makefile" 'SUBLEVEL\s*=\s*0'     "次版本 = 0"

# ---- LVGL -----------------------------------------------------------------
echo
echo "[LVGL 9.6.0]"
expect_file "$SRC/lvgl-9.6.0/lvgl.h"                             "入口头文件 lvgl.h"
expect_file "$SRC/lvgl-9.6.0/include/lvgl/lv_version.h"          "版本头文件"
expect_file "$SRC/lvgl-9.6.0/src/core/lv_obj.c"                  "核心对象源码"
expect_line "$SRC/lvgl-9.6.0/include/lvgl/lv_version.h" 'VERSION_MAJOR\s+9' "主版本 = 9"
expect_line "$SRC/lvgl-9.6.0/include/lvgl/lv_version.h" 'VERSION_MINOR\s+6' "次版本 = 6"

# ---- 污染检查 -------------------------------------------------------------
echo
echo "[干净度检查]"
# 多仓布局：sources/<树>/.git 是正常的，每棵树本来就是一个独立仓库；
# 只把更深层的嵌套 .git 当污染（说明树里被塞了别的仓库或子模块）
STRAY_GIT="$(find "$SRC" -mindepth 3 -name '.git' -print -quit 2>/dev/null)"
if [ -n "$STRAY_GIT" ]; then
  bad "源码树内部有嵌套 .git：$STRAY_GIT"
else
  ok "无嵌套 .git（四棵树各自是独立仓库，这是期望状态）"
fi
REPO_N=0
for d in u-boot-2026.10 linux-7.3.6 busybox-1.38.0 lvgl-9.6.0; do
  [ -e "$SRC/$d/.git" ] && REPO_N=$((REPO_N+1))
done
if [ "$REPO_N" -eq 4 ]; then
  ok "四棵树都是 git 仓库（git 模式）"
else
  ok "四棵树中有 $REPO_N 个是 git 仓库（纯拷贝模式，不影响编译）"
fi
# 顶层不许出现压缩包；树内部上游自带的测试数据（*.tar.*）不算
TOPDIR_TAR="$(find "$SRC" -maxdepth 1 \( -name '*.tar.*' -o -name '*.tgz' -o -name '*.zip' \) -print -quit 2>/dev/null)"
if [ -n "$TOPDIR_TAR" ]; then
  bad "sources/ 顶层存在压缩包（应按要求直接放源码树）：$TOPDIR_TAR"
else
  ok "顶层无压缩包"
fi
if [ -n "$(find "$SRC/linux-7.3.6" -maxdepth 1 -name '.config' -print -quit 2>/dev/null)" ]; then
  bad "linux 源码树里有残留 .config"
else
  ok "无残留 .config"
fi
# 大小写坑：Linux 内核 .gitignore 里有 `*.s`，在 Windows 大小写不敏感的文件系统上
# 会把所有 .S 汇编文件一起忽略掉，clone 出来就少 1300 多个启动/中断汇编
ASM_N="$(find "$SRC/linux-7.3.6/arch" -name '*.S' 2>/dev/null | wc -l)"
if [ "$ASM_N" -ge 500 ]; then
  ok "linux 汇编文件齐备（arch/ 下 $ASM_N 个 .S）"
else
  bad "linux 汇编文件缺失（arch/ 下只有 $ASM_N 个 .S，正常 1300+）"
fi

echo
if [ "$FAIL" -eq 0 ]; then
  echo -e "\033[32m四棵源码树齐备，可以开始编译。\033[0m"
  echo
  exit 0
fi
echo -e "\033[31m共 $FAIL 项不通过，先修再编。\033[0m"
echo
exit 1
