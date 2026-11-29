#!/usr/bin/env bash
# ============================================================================
# 00-check-env.sh —— 编译环境自检（只读，不修改系统）
#
# 用法：  bash tools/00-check-env.sh
# 作用：  检查宿主编译器、交叉工具链、打包工具是否齐全；
#         缺什么就把对应的 apt 命令打出来，你自己决定装不装。
# 退出码：0 = 全部就绪；1 = 有缺失项
# ============================================================================
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CROSS="${CROSS_COMPILE:-arm-linux-gnueabihf-}"
MISSING=()
MISSING_PKGS=()

c_ok()   { printf '  \033[32m[ OK ]\033[0m %-28s %s\n' "$1" "${2:-}"; }
c_bad()  { printf '  \033[31m[FAIL]\033[0m %-28s %s\n' "$1" "${2:-}"; }

need() {         # need <显示名> <可执行文件> <apt 包名>
  local name="$1" bin="$2" pkg="$3"
  if command -v "$bin" >/dev/null 2>&1; then
    c_ok "$name" "$(command -v "$bin")"
  else
    c_bad "$name" "命令 '$bin' 不存在"
    MISSING+=("$name")
    MISSING_PKGS+=("$pkg")
  fi
}

echo
echo "=========================================================="
echo " i.MX6ULL Mini 新工程 —— 编译环境自检"
echo " 工程根：$ROOT"
echo " 目标交叉前缀：$CROSS"
echo "=========================================================="
echo
echo "[1/4] 宿主基础工具"
need "make"         make        build-essential
need "host gcc"     gcc         build-essential
need "bison"        bison       bison
need "flex"         flex        flex
need "bc"           bc          bc
need "dtc"          dtc         device-tree-compiler
need "mkimage"      mkimage     u-boot-tools
need "python3"      python3     python3
need "sha256sum"    sha256sum   coreutils
need "sed/awk"      sed         sed

echo
echo "[2/4] 交叉工具链（$CROSS)"
need "${CROSS}gcc"  "${CROSS}gcc"  "gcc-arm-linux-gnueabihf"
need "${CROSS}ld"   "${CROSS}ld"   "binutils-arm-linux-gnueabihf"
need "${CROSS}objcopy" "${CROSS}objcopy" "binutils-arm-linux-gnueabihf"

echo
echo "[3/4] 镜像打包工具（做 SD 整盘镜像用）"
need "sfdisk"       sfdisk      fdisk
need "mkfs.ext4"    mkfs.ext4   e2fsprogs
need "debugfs"      debugfs     e2fsprogs
need "dd"           dd          coreutils

echo
echo "[4/4] 工程内容"
if [ -d "$ROOT/sources/linux-7.3.6" ] && [ -d "$ROOT/sources/u-boot-2026.10" ] \
   && [ -d "$ROOT/sources/busybox-1.38.0" ] && [ -d "$ROOT/sources/lvgl-9.6.0" ]; then
  c_ok "四棵源码树" "sources/ 齐全"
else
  c_bad "四棵源码树" "sources/ 不完整，请检查仓库是否被裁剪"
  MISSING+=("sources")
  MISSING_PKGS+=("")
fi

echo
if [ ${#MISSING[@]} -eq 0 ]; then
  echo -e "\033[32m全部就绪，可以执行 tools/build-all.sh\033[0m"
  echo
  exit 0
fi

echo -e "\033[31m缺失 ${#MISSING[@]} 项：${MISSING[*]}\033[0m"
echo
echo "离线安装（推荐，用仓库自带的 deb，不需要联网）："
if ls "$ROOT/toolchain"/*.deb >/dev/null 2>&1; then
  echo "  sudo dpkg -i $ROOT/toolchain/*.deb"
else
  echo "  （toolchain/ 目录为空，见下一段联网安装）"
fi
echo
echo "联网安装（Ubuntu 22.04 / 24.04 通用）："
echo "  sudo apt update && sudo apt install -y \\"
echo "      build-essential bison flex bc device-tree-compiler u-boot-tools \\"
echo "      gcc-arm-linux-gnueabihf binutils-arm-linux-gnueabihf \\"
echo "      fdisk e2fsprogs rsync git"
echo
exit 1
