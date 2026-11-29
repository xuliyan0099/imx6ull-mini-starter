# imx6ull-mini-starter

正点原子 **i.MX6ULL Mini** 的"从零到跑起来"工程：**源码自带、断网可编、一条命令出镜像**。

- 板子：Alientek i.MX6ULL Mini（Cortex-A7 单核 / 512 MB DDR3 / ATK-4.3 RGB LCD 800×480 / GT911 触摸 / 百兆网 / USB OTG+Host / SD 卡 / WM8960 音频）
- U-Boot：**功能全开** —— 103 项配置全部生效，87 个命令开关（网络启动、USB 下载、菜单启动、fdt 现场编辑、调试全家桶）
- 内核：**按板载外设裁剪** —— 只留 i.MX6UL 一颗 SoC，关掉 Wi-Fi/蓝牙/PCIe/NAND/CEC/SMP，zImage 6.66 MB
- 根文件系统：BusyBox 1.38 静态 + LVGL 9.6 仪表盘静态，rootfs 里**一个 `.so` 都不用**
- 产物：一张 256 MiB SD 整盘镜像，插上就能跑

---

## 实测数据（不是估计值）

本工程在 Ubuntu 24.04 容器（gcc 13、`-j12`）里完整跑通过一遍：

| 产物 | 大小 | 说明 |
|---|---|---|
| `u-boot-dtb.imx` | **609,280 B** | Boot ROM 上限 4 MiB，还有 6 倍余量 |
| `zImage` | **6,988,416 B** | 全量配置 10 MB 出头，裁掉三成多 |
| `imx6ull-alientek-mini-4.3.dtb` | **34,692 B** | |
| `lvgl_demo` | **849,592 B** | `statically linked` ARM 程序 |
| `rootfs.tar.bz2` | **8.66 MB** | 大头是里面的 6.66 MB 内核 |
| `imx6ull-mini-sdcard.img` | **256 MiB** | 单分区，IVT 在偏移 1024 |

U-Boot 构建日志末尾那句 `片段 103 条全部生效` 是这套工程的核心自检：Kconfig 在 `depends on` 不满足时会**静默丢弃**选项、`make` 照样成功退出，不核对的话你只会在板子上发现"怎么没有 i2c 命令"。

## 先把代码拿全（五个仓库）

本工程按 `repo` 多仓组织：本仓库只放板级配置与脚本，四棵上游源码树各自独立成仓。

**方式一：repo（推荐，Linux / WSL）**

```bash
git clone git@github.com:xuliyan0099/imx6ull-mini-starter.git work && cd work
repo init -u git@github.com:xuliyan0099/imx6ull-mini-starter.git -b main
repo sync -c -j4        # 四棵树落到 sources/ 下，约 2 GB
```

**方式二：纯 git，五条命令**（Windows 上不想装 repo 就用这个）

```powershell
git clone git@github.com:xuliyan0099/imx6ull-mini-starter.git work
cd work
git clone git@github.com:xuliyan0099/imx6ull-mini-starter-uboot.git   sources/u-boot-2026.10
git clone git@github.com:xuliyan0099/imx6ull-mini-starter-linux.git   sources/linux-7.3.6
git clone git@github.com:xuliyan0099/imx6ull-mini-starter-busybox.git sources/busybox-1.38.0
git clone git@github.com:xuliyan0099/imx6ull-mini-starter-lvgl.git    sources/lvgl-9.6.0
```

两种方式得到的目录结构完全一致，之后按下面的四条命令走。多仓的取舍、锁版本、`repo` 常见坑都在 `docs/12-多仓与repo.md`。

## 目录长什么样

```
imx6ull-mini-starter/
├── default.xml     ← repo 清单：四棵源码树各自是独立仓库（见 docs/12）
├── board/          ← 你要改的东西都在这（板级配置，文本、可读、可 diff）
│   ├── uboot/        defconfig + uboot-fragment.cfg（103 项）+ 两个补丁
│   ├── linux/        dts + kernel.config + trim-disabled.cfg（裁剪清单）
│   ├── busybox/      busybox.config（CONFIG_STATIC=y）
│   └── rootfs/       etc/inittab、etc/init.d/rcS、fstab、profile
├── app/lvgl/       ← LVGL 仪表盘应用（改界面改这里）
├── sources/        ← 四棵上游源码树，原样封存，构建时直接用（2.07 GB / 15 万文件）
│   ├── u-boot-2026.10/   linux-7.3.6/   busybox-1.38.0/   lvgl-9.6.0/
│   └── VERSIONS.md
├── tools/          ← 九个构建脚本，每个都能单独跑
├── docs/           ← 15 篇文档，每篇都有"照敲 + 自检 + 卡住了看这里"
├── build/          ← 编译中间产物（不入库）
└── out/            ← 最终产物（不入库）
```

`sources/` 下的四个目录是四个**独立 Git 仓库**（`imx6ull-mini-starter-uboot/-linux/-busybox/-lvgl`），由 `default.xml` 编排、用 `repo sync` 或 `git clone` 检出；本仓库不跟踪它们（`.gitignore` 已排除），所以改内核只推内核那个仓，不牵动另外三棵。

## 四条命令

在 Ubuntu 22.04 / 24.04（或 WSL2 Ubuntu）里：

```bash
bash tools/00-check-env.sh      # 缺什么会告诉你装什么
bash tools/01-check-sources.sh  # 源码树是否齐全（1 秒）
bash tools/build-all.sh         # U-Boot → 内核 → LVGL → rootfs → SD 镜像
bash tools/verify-image.sh      # 六段产物自检 + 生成 SHA256SUMS
```

四核机器约 15～20 分钟，时间主要花在内核。编完 `out/` 里就是：

| 文件 | 说明 |
|---|---|
| `u-boot-dtb.imx` | 写到 SD 卡偏移 1024 字节 |
| `zImage` | 内核 |
| `imx6ull-alientek-mini-4.3.dtb` | 设备树 |
| `lvgl_demo` | 静态链接的界面程序 |
| `rootfs.tar.bz2` | 根文件系统 |
| `imx6ull-mini-sdcard.img` | **整盘镜像，直接烧这张卡** |

## SD 卡布局（唯一要记住的三个数字）

```
偏移 1024      u-boot-dtb.imx（IVT magic d1002040）
偏移 4 MiB     ext4 根分区（起始扇区 8192）
                └─ /boot/zImage、/boot/*.dtb
```

单分区的好处：烧卡出错时只有一种错法。不用记"内核在 FAT、根在 ext4"两套路径。

## 文档从哪读

| 文档 | 内容 |
|---|---|
| `docs/00-总览.md` | 四层固件、启动链、SD 布局，十分钟建立全局观 |
| `docs/01-环境准备.md` | 装交叉编译器与工具，跑通环境自检 |
| `docs/02-代码来源与目录.md` | 为什么源码直存、四棵树版本、板级差异在哪 |
| `docs/03-编译U-Boot.md` | 103 项全功能配置、三个编译坑（含 CI_UDC 互斥） |
| `docs/04-编译内核.md` | 按外设裁剪的方法论：只写"关掉什么" |
| `docs/05-制作rootfs与LVGL.md` | BusyBox 静态、LVGL 静态、rcS 启动顺序 |
| `docs/06-打包整盘镜像.md` | MBR + U-Boot@1024 + ext4@4MiB 的来龙去脉 |
| `docs/07-烧写SD卡.md` | Linux `dd` 与 Windows Etcher 两种 |
| `docs/08-串口与首次启动.md` | 接线、上电看到什么、逐条验收命令 |
| `docs/09-网络启动TFTP_NFS.md` | TFTP + NFS 根，改内核不用重做镜像 |
| `docs/10-故障排查手册.md` | 按"你看到的最后一行字"查 |
| `docs/11-完整复现校验.md` | 干净机器复演 + 断网验证 + sha256 对照 |
| `docs/12-多仓与repo.md` | 四仓拆分、`repo init/sync` 用法、Windows 与 WSL 的坑 |
| `docs/A-U-Boot命令速查.md` | 87 个命令的分组速查 + 实操序列 |
| `docs/B-内核配置逐项说明.md` | 每个 CONFIG 为什么留、为什么删 |

## 三条硬规矩

1. **不改 `sources/`**。要改板级行为，改 `board/` 里的文件，构建脚本会把它覆盖到源码树。真需要改上游代码，写成 `board/uboot/*.patch` 由脚本幂等应用（`0002` 就是这样）。
2. **不联网也能编**。源码就在仓库里，构建过程中没有任何 `git clone` / `curl` / 解压动作。用 `unshare -rn` 可以验证。
3. **配置里值后面不许跟注释**。`merge_config.sh` 是逐行文本拼接，不解析 `#`。注释单独成行。

## 版本

U-Boot 2026.10（板级提交 `d0d39264`）· Linux 7.3.6 · BusyBox 1.38.0 · LVGL 9.6.0 —— 详见 `sources/VERSIONS.md`。
