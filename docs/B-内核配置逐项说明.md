# B 内核配置逐项说明

## 这份文档有什么用

`board/linux/trim-disabled.cfg` 是"关掉什么"，这篇是"为什么关、关了省多少、什么情况下该打开"。改内核配置时先看这里，能省掉反复试错。

## 一、必须保留的（关了就用不了）

| 配置项 | 作用 | 关掉会怎样 |
|---|---|---|
| `CONFIG_DRM=y` + `CONFIG_DRM_MXSFB=y` | LCDIF 显示控制器，走 DRM 框架 | 没有 `/dev/fb0`，LVGL 直接黑屏 |
| `CONFIG_FB=y` | fbdev 兼容层 | mxsfb 的 DRM 驱动依赖它做 fbdev 模拟 |
| `CONFIG_BACKLIGHT_PWM=y` | PWM 背光 | 屏能画但全黑（这个坑最容易误判成驱动问题） |
| `CONFIG_MMC_SDHCI_ESDHC_IMX=y` | SD 卡控制器 | 找不到根分区，panic |
| `CONFIG_FEC=y` | 百兆网口 | 无 eth0，TFTP/NFS 全废 |
| `CONFIG_EXT4_FS=y` | 根文件系统 | 挂不上根分区 |
| `CONFIG_DEVTMPFS=y` + `CONFIG_DEVTMPFS_MOUNT=y` | 自动生成 `/dev` | 没有 `/dev/null`、`/dev/fb0`，什么都跑不起来 |
| `CONFIG_TOUCHSCREEN_GOODIX=y` | GT911 电容触摸 | 屏能显示但点不了 |
| `CONFIG_SND_SOC_WM8960=y` + `CONFIG_SOUND=y` | 板载音频 codec | 没声卡 |
| `CONFIG_CAN=y` | 板上有 CAN 收发器（dts 有 `regulator-can-3v3`） | CAN 口不可用 |
| `CONFIG_PINCTRL_IMX6=y` | 引脚复用 | 几乎所有外设都起不来 |
| `CONFIG_CPU_FREQ=y` + `CONFIG_THERMAL=y` | 降频与温控 | 满频跑，6ULL 会明显发热 |

## 二、裁掉的：板子上根本没有

| 配置项 | 为什么关 | 依据 |
|---|---|---|
| `CONFIG_WLAN` | 没有 Wi-Fi 模块 | 硬件清单 |
| `CONFIG_CFG80211` | 无线协议栈核心。**7.x 起它不再挂在 WLAN 下面**，必须单独关，否则 `net/mac80211` 照样编（实测 9 MB 的 .o） | 第一次裁剪的实测教训 |
| `CONFIG_MAC80211` | 同上，软 MAC 层 | —— |
| `CONFIG_RFKILL` | 无线开关，没有无线就没意义 | —— |
| `CONFIG_BT` | 没有蓝牙 | 硬件清单 |
| `CONFIG_MTD` | 没有 NAND / NOR / SPI-NOR | 板子只有 SD |
| `CONFIG_ATA` | 没有 SATA | —— |
| `CONFIG_SCSI` | 没有 SCSI 控制器；U 盘走 `USB_STORAGE`，不需要它 | —— |
| `CONFIG_PCI` | **i.MX6ULL 没有 PCIe 控制器**（6Q/6DL 才有）。留着会编 `drivers/pci` 加 `sound/pci` | SoC 手册 |
| `CONFIG_MEDIA_SUPPORT` | 没有摄像头/MIPI/HDMI，整块 V4L2/DVB/RC 都不要 | —— |
| `CONFIG_MEDIA_CEC_SUPPORT` | **独立开关**，不跟着 MEDIA_SUPPORT 关。实测它单独把 `drivers/media` 拖进 146 个 .o | 实测教训 |
| `CONFIG_W1` | 没有 1-Wire 器件 | —— |
| `CONFIG_IEEE802154` | 没有 802.15.4 | —— |
| `CONFIG_STAGING` | 厂商试验田，与板子无关 | —— |

## 三、裁掉的：板上有但演示用不到

| 配置项 | 说明 | 想打开的话 |
|---|---|---|
| `CONFIG_IIO` | 内部 ADC 的框架。板子有 ADC，但演示不读 | 要做电压采集就打开，并加 `CONFIG_IMX7D_ADC` |
| `CONFIG_IPV6` | 内网 TFTP/NFS 全走 IPv4 | 要连 IPv6 网络时打开 |
| `CONFIG_BPF_SYSCALL` | 没有 eBPF 需求 | 跑 bcc/tracee 之类才需要 |
| `CONFIG_KEXEC` | 不做内核热切换 | —— |
| `CONFIG_PERF_EVENTS` | 不做 PMU 采样 | 要用 `perf` 时打开 |
| `CONFIG_SND_PCI` / `SND_ISA` / `SND_USB` | 没有对应声卡；板载是 WM8960（走 ASoC） | 插 USB 声卡时打开 `SND_USB` |
| `CONFIG_DRM_TESTS` | DRM 自测框架，只给内核开发者 | —— |

## 四、SoC 与架构

| 配置项 | 值 | 原因 |
|---|---|---|
| `CONFIG_SOC_IMX6UL` | **y** | i.MX6ULL 归在 6UL 家族里（同一份 `arch/arm/mach-imx/mx6` 代码，靠 dts 区分） |
| `CONFIG_SOC_IMX6Q` | n | 6Q/6DL 是四核 Cortex-A9，代码完全用不到 |
| `CONFIG_SOC_IMX6SL` / `SLL` | n | 电子书 SoC |
| `CONFIG_SOC_IMX6SX` | n | 带 Cortex-M4 的异构 SoC |
| `CONFIG_ARCH_MULTI_V6` | n | Cortex-A7 是 ARMv7，v6 平台代码纯占地方 |
| `CONFIG_SMP` | **n** | **6ULL 是单核 Cortex-A7**。留着 SMP 会编调度器 IPI、secondary CPU 启动、per-CPU 变量，全是死代码 |

## 五、最容易搞反的一条：`CONFIG_MODULES`

直觉是"不要模块 → `MODULES=n` → rootfs 更简单"。**这是错的**，而且错得很贵。

Kconfig 的规则：**`MODULES=n` 时，所有 `=m` 的三态符号会被提升成 `=y`**。

后果：

- base 配置里几百个 `=m` 的驱动（各种显卡、网卡、DRM 面板、文件系统）全被链接进 vmlinux
- 实测 zImage 从 7.45 MB 反而涨到 10 MB 以上
- 还会把 `drivers/gpu/drm/msm`（高通 GPU）、`panel-edp`（eDP 屏）这种跟板子八竿子打不着的驱动编进来

正确做法：

```text
CONFIG_MODULES=y        # 保持 =m 的驱动不参与 zImage 链接
                        # 但我们从不执行 modules_install
                        # → rootfs 里一个 .ko 都没有，效果等于"不要模块"
```

判断标准：`ls out/ | grep -c '\.ko'` 永远是 0，而 zImage 明显更小。

以后真要用某个 `=m` 驱动（比如插个 USB 网卡），两条路：在 trim 里把它改成 `=y`（编进内核，最省事），或者真正做一次 `modules_install`（要维护 `.ko` 与内核版本一致，不推荐新手走）。

## 六、怎么自己继续裁

**不要靠猜，靠量。** 编完一次之后：

```bash
cd build/linux
du -sm drivers/* net/* fs/* sound crypto lib | sort -rn | head -20
```

哪个目录大得离谱，就去 `grep` 它对应的 `CONFIG_` 顶层开关。

几个常见的大头和我没动的理由：

| 目录 | 体积 | 为什么留着 |
|---|---|---|
| `drivers/gpu/drm` | 大 | MXSFB 在里面，同目录无法单独剥离 |
| `sound/soc` | 中等 | WM8960 与 i.MX SAIF 在里面 |
| `lib/` | 大 | zstd/lz4/xz 解压器 + 位图运算，内核基础设施 |
| `fs/nfs` + `net/sunrpc` | 中等 | NFS 根文件系统要用（09 篇） |
| `crypto/` | 中等 | ext4、网络栈、SSH 都会间接用到基础算法 |

想再瘦，可以关 `CONFIG_NFS_FS`（省 20 MB 的 .o，但 09 篇的网络启动就没了）、`CONFIG_SOUND`（省 37 MB，但没声音）。**这是取舍，不是对错**。

### 两处刻意不削（已定稿，别再问"是不是漏了"）

| 项目 | 现状 | 理由 |
|---|---|---|
| WM8960 音频 | `CONFIG_SOUND=y` + `CONFIG_SND_SOC_WM8960=y` 保留 | 板载 codec 加喇叭能直接用；关掉省不了几个 MB，但这是块带音频的板子，砍了等于自废一半外设 |
| 红外遥控 `CONFIG_RC_CORE=y` | 保留，约百 KB | 它不受 `MEDIA_SUPPORT` 管辖，要单独关；配套的 `RC_DEVICES` 也没开。留着不碍事，削它得再编译一轮内核，收益不到 0.2% |

这两条是**结论不是待办**：zImage 6.66 MB 已经够小，继续往下的边际收益远小于"外设不全"带来的麻烦。

## 七、改完怎么验证没裁坏

三条硬指标，编完立刻能查：

```bash
# 1. 关键驱动还在不在（这五个缺一个就上不了板）
grep -E '^CONFIG_(DRM_MXSFB|FEC|MMC_SDHCI_ESDHC_IMX|TOUCHSCREEN_GOODIX|SND_SOC_WM8960)=y' out/kernel.config
# 期望五行全中

# 2. 该关的真关了
grep -E '^# CONFIG_(WLAN|CFG80211|PCI|MEDIA_SUPPORT|MTD|SCSI|SMP) is not set' out/kernel.config
# 期望七行全中

# 3. 体积
ls -l out/zImage
# 超过 8 MB 说明还有大块没裁
```

**第 1 条最关键**。裁内核最容易犯的错是把要用的也关掉了，而这种错编译阶段完全看不出来，只有上板才发现屏黑、没网、触摸失灵。
