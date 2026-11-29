# 03 编译 U-Boot

## 这一步要达成什么

编出一个 `u-boot-dtb.imx`，它是板子上电后跑的第一段代码。编完你会拿到三样东西：镜像本身、配置快照、本次启用的命令清单（87 个）。

## 前提

- 01 环境准备做完，`bash tools/00-check-env.sh` 返回 0
- `sources/u-boot-2026.10` 存在

## 板级 defconfig 只有 60 行，为什么功能却很全

先看基础 defconfig 给了什么：

```bash
cat board/uboot/mx6ull_alientek_mini_defconfig
```

它只保证"能启动"：MMC、ext4/fat、FAT、环境变量、网口 PHY、串口、pinmux、regulator。**一个网络命令都没有，没有 USB，没有 bootmenu，没有历史补全。**

全功能靠 `board/uboot/uboot-fragment.cfg` 叠上去，9 组 103 项：

| 组 | 内容 | 条数 |
|---|---|---|
| 1 启动 | bootm/bootz、FIT、fdt 编辑、bootmenu、3 秒倒计时 | 10 |
| 2 存储 | part/gpt/mbr/lsblk、mmc、fat、ext4 可写、通用 fs | 9 |
| 3 网络 | net 老协议栈、dhcp/tftp/nfs/pxe/dns/wget、mii/mdio | 15 |
| 4 USB | 主机 EHCI + 设备侧 UMS/fastboot/DFU | 25 |
| 5 调试 | 内存、crc32/md5/sha1/hash、loadb、解压、rtc、xxd | 21 |
| 6 交互 | 行编辑、Tab 补全、历史、长帮助 | 4 |
| 7 外设 | dm/gpio/i2c/regulator/pwm/adc/pinmux | 8 |
| 8 显示 | VIDEO + MXS LCDIF + bmp + splash | 4 |
| 9 环境 | saveenv/export/import/edit/grep | 6 |
| 10 上层开关 | DM_I2C + SYS_I2C_MXC、DM_PWM + PWM_IMX | 4 |

## 照着敲

```bash
cd <工程根目录>
bash tools/build-uboot.sh
```

脚本内部按顺序做六件事，日志里能看到 `[uboot] 步骤 N/5`：

1. 把 `board/uboot/mx6ull_alientek_mini_defconfig` 拷进 `sources/u-boot-2026.10/configs/`
2. 确认 0001 板级移植补丁已在源码树里（跳过）；应用 0002 LCDIF 补丁（幂等）
3. `make O=build/uboot mx6ull_alientek_mini_defconfig`
4. `merge_config.sh` 叠加片段 → `olddefconfig` 收敛依赖
5. `make -j$(nproc)`
6. 导出产物 + 逐条核对片段是否都生效

## ✅ 自检

```bash
ls -l out/u-boot-dtb.imx
```

期望看到（这是本机实测值）：

```
-rw-r--r-- 1 user user 609280 out/u-boot-dtb.imx
```

609,280 字节 = **595 KB**。上限是 4 MiB（Boot ROM 的限制），还有六倍余量。

再看核对结果，日志末尾应该正好是这几行：

```
[uboot] 产物 out/u-boot-dtb.imx  609280 字节（595 KB）
[uboot] 配置快照 out/uboot.config
[uboot] 命令开关 87 个 → out/uboot-cmd-list.txt
[uboot] 核对片段生效情况
[uboot] 片段 103 条全部生效
```

**"103 条全部生效"这句话是这套脚本的核心价值**。Kconfig 有个很坑的行为：`depends on` 不满足时，它不报错，直接把你的选项丢掉，`make` 照样成功退出。你会在板子上发现"怎么没有 i2c 命令"，然后查一整天。脚本在最后逐条比对最终 `.config`，丢一条就报一条。

验证 IVT 头（i.MX 的引导头，必须是 `d1002040` 开头）：

```bash
xxd -l 32 -s 1024 out/u-boot-dtb.imx | head -1
```

期望第二列出现 `d100 2040`。

## 编译时踩过的三个坑（脚本里都已经处理）

### 坑 1：片段里注释写在值后面

`merge_config.sh` 是逐行文本拼接，不认 `#`。写

```
CONFIG_BOOTDELAY=3        # 三秒
```

它会把 `3        # 三秒` 整串当成值，Kconfig 报：

```
.config:1575:warning: symbol value '3    # 三秒' invalid for BOOTDELAY
```

然后进入 `Restart config...` 交互式追问。在后台/容器里没有 stdin，它会**无限循环刷屏，看起来像"卡死"**。脚本现在会 `grep 'invalid for'` 直接报错退出，并且所有 `make` 都带 `</dev/null` + `timeout 300` 双保险。

### 坑 2：`CI_UDC` 和 `DM_USB_GADGET` 互斥

i.MX6ULL 的 OTG 控制器是 ChipIdea，只能走 `CONFIG_CI_UDC`；而它的 Kconfig 写着：

```
depends on !DM_USB_GADGET
```

不显式关掉 `DM_USB_GADGET`，`CI_UDC` 根本不会出现在可选项里，连带 `ums`、`fastboot`、`DFU` 三个功能全落空。片段里那一行 `# CONFIG_DM_USB_GADGET is not set` 不是装饰。

### 坑 3：`MXS_LCDIF_BASE` 上游没定义

打开 `CONFIG_VIDEO_MXS` 后编译报：

```
drivers/video/mxsfb.c:61:64: error: 'MXS_LCDIF_BASE' undeclared
   did you mean 'MXS_BCH_BASE'?
```

因为 `arch/arm/include/asm/arch-mx6/imx-regs.h` 只给了 `MX6UL_LCDIF1_BASE_ADDR`，而 `mxsfb.c` 直接用 `MXS_LCDIF_BASE`。这个宏在 `colibri-imx6ull.h`、`pico-imx6ul.h` 里都是**板级头文件自己补的**，`mx6ullevk.h` 没补。

`board/uboot/0002-uboot-lcdif-base.patch` 就是补这 10 行（含注释），构建时自动打、幂等。

## 卡住了看这里

**`片段 N 条，其中 M 条未生效`**

看它列出来的名字，然后查 `sources/u-boot-2026.10/**/Kconfig` 里那个符号的 `depends on`。本工程已经踩过的四例：

| 命令 | 缺失的上层 | 结论 |
|---|---|---|
| `CMD_I2C` | `DM_I2C \|\| SYS_I2C_LEGACY` | 加 `DM_I2C` + `SYS_I2C_MXC` ✅ 已修 |
| `CMD_PWM` | `DM_PWM` | 加 `DM_PWM` + `PWM_IMX` ✅ 已修 |
| `CMD_CLK` | `CLK` | i.MX6ULL 有 `CLK_IMX6UL`，但主线所有 6ULL 板子都没开，改了会动 UART/MMC 分频，没板实测 → 不开 |
| `CMD_WDT` / `CMD_RTC` | `WDT` / `DM_RTC` | i.MX 只有老的 `IMX_WATCHDOG`（非 DM），RTC 只有 Marvell 的 `DM_RTC` → 上游还没驱动，不开 |

**`patch: **** Only garbage was found in the patch input`**

`0002` 补丁被 Windows 改成 CRLF 了。仓库 `.gitattributes` 已声明 `*.patch text eol=lf`，但本地文件可能已经脏：

```bash
sed -i 's/\r$//' board/uboot/0002-uboot-lcdif-base.patch
```

**`fatal error: openssl/opensslv.h: No such file`**

```bash
sudo apt install libssl-dev
```

**编译中途 OOM 被杀**

`-j$(nproc)` 在 4 GB 内存的机器上会撑爆。降并发：

```bash
JOBS=4 bash tools/build-uboot.sh
```
