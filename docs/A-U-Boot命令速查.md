# A U-Boot 命令速查

## 这份清单从哪来

不是抄文档，是**从实际编出来的 `.config` 里反推的**。`out/uboot-cmd-list.txt` 是本机实测 87 个命令开关的原始列表，构建时自动生成。你改了片段、重新编译，这份清单会跟着变。

## 怎么在板子上看

```text
=> help            # 列出所有可用命令
=> help mmc        # 看某个命令的完整用法（SYS_LONGHELP 已开）
=> ?               # 同上
```

## 启动与镜像

| 命令 | 干什么 | 备注 |
|---|---|---|
| `bootz` | 启动 zImage | **实际用的是这个** |
| `bootm` | 启动 uImage / FIT | `CONFIG_FIT=y`，以后想打 itb 就能用 |
| `bootmenu` | 上电菜单 | 3 秒倒计时，SD / TFTP / U 盘 三选一 |
| `bdinfo` | 看 DRAM 大小、代码重定位地址 | 怀疑 DDR 没配对时先看它 |
| `iminfo` | 校验 u-boot.imx 的 IVT 头 | 确认烧进去的镜像合法 |
| `source` | 执行内存里的脚本 | 配合 `loadb` 灌脚本调试 |
| `fdt` | 启动前现场改设备树 | `fdt addr` / `print` / `set` / `resize`，调 LCD 时序不用重编 dtb |

## 存储

| 命令 | 干什么 |
|---|---|
| `mmc dev/info/part/rescan/hwpartition` | 切设备、看容量、看分区、重新扫卡 |
| `lsblk` | 一眼看清块设备树，排 "mmc 0 还是 mmc 1" 最省时间 |
| `part` | 查看/设置当前设备分区 |
| `mbr` / `gpt` | 两种分区表操作 |
| `ext4ls` / `ext4load` / `ext4write` / `ext4size` | ext4 读写 |
| `fatls` / `fatload` / `fatwrite` / `fatmkdir` / `fatrm` | FAT 读写 |
| `ls` / `load` / `size` | 通用版，自动识别文件系统，不用记前缀 |

## 网络

| 命令 | 干什么 | 典型用法 |
|---|---|---|
| `dhcp` | 自动拿 IP | `dhcp` |
| `ping` | 确认网线/PHY 通 | `ping 192.168.1.1` |
| `tftpboot` | 从 TFTP 拉内核/dtb | `tftpboot 0x82000000 zImage` |
| `tftpput` | 把内存内容传回服务器 | 抓 dmesg 出来不用拔卡 |
| `nfs` | 挂网络根文件系统 | `nfs 0x82000000 192.168.1.2:/nfs/zImage` |
| `pxe` | PXE 网络启动 | |
| `dns` | 解析主机名 | |
| `wget` | 直接从 HTTP 拉文件到内存 | 没有 TFTP 服务器时的救命稻草 |
| `mii` / `mdio` | 读 PHY 寄存器 | 网口不通时看自协商状态 |
| `sntp` | 网络对时 | |

## USB

| 命令 | 干什么 | 什么时候救命 |
|---|---|---|
| `usb start/info/tree/storage` | 主机模式，接 U 盘、USB 键鼠 | 从 U 盘启动 |
| `ums`（`usb_mass_storage`） | 把 SD 卡当 U 盘暴露给 PC | **板子变砖时最后的退路**：U-Boot 还能跑就能把卡挂到 PC 上备份/恢复 |
| `fastboot` | 走 fastboot 协议 | PC 上 `fastboot flash` 一条命令烧完 |
| `dfu` | DFU 升级 | 目标设备号写成 mmc 即可刷卡 |

fastboot/DFU 的共同前提：`CONFIG_CI_UDC` 生效 + `CONFIG_DM_USB_GADGET` 关闭。见 03 篇坑 2。

## 调试

| 命令 | 干什么 |
|---|---|
| `md` / `mm` / `mw` / `cp` / `cmp` | 内存读写比较，查寄存器值必备 |
| `meminfo` | 看内存布局和可用区域 |
| `crc32` / `md5sum` / `sha1sum` / `hash` | 校验镜像完整性 |
| `random` | 生成随机数 |
| `setexpr` | shell 里做算术和字符串截取，写启动脚本绕不开 |
| `itest` | 整数比较，`if` 判断靠它 |
| `loadb` | 串口 kermit 下载（`loads`/`loadx`/`loady` 一并带出） |
| `unzip` / `lzmadec` / `unlz4` | 内存里解压缩 |
| `icache` / `dcache` / `flush` | 改完内存要刷 cache 才看得到效果 |
| `xxd` | 十六进制 dump，核对二进制头最直观 |
| `cls` / `clear` | 清屏 |
| `sleep` / `echo` | 写脚本用 |

## 外设

| 命令 | 干什么 |
|---|---|
| `dm tree` / `dm uclass` / `dm devres` | **设备没 probe 时第一个要看的就是它** |
| `gpio status/set` | 点灯、读按键，验证引脚复用是否生效 |
| `i2c probe/md/mw` | 扫 GT911 触摸、WM8960 音频 codec |
| `pwm` | 背光亮度、蜂鸣器 |
| `adc` | 读内部 ADC 通道 |
| `regulator` | 看各电源域电压和开关状态 |
| `pinmux` | 看每个引脚当前复用成什么功能 |

## 环境变量

| 命令 | 干什么 |
|---|---|
| `printenv` / `setenv` / `editenv` | 老三样 |
| `saveenv` | 把环境写回 SD 卡 |
| `env export` / `env import` | 环境导出/导入（换板子时搬配置） |
| `env grep` | 模糊搜环境变量 |
| `run` | 执行环境里的脚本变量 |
| `history` | 命令历史（上下键翻） |

## 六个最常用的实操序列

**1. 看看卡识别没识别、分区分对没**

```text
=> mmc list
=> mmc dev 0
=> mmc info
=> part list mmc 0
```

**2. 从 SD 卡启动（U-Boot 里手工走一遍 bootcmd）**

```text
=> ext4load mmc 0:1 0x82000000 /boot/zImage
=> ext4load mmc 0:1 0x83000000 /boot/imx6ull-alientek-mini-4.3.dtb
=> setenv bootargs console=ttymxc0,115200 root=/dev/mmcblk0p1 rw rootwait
=> bootz 0x82000000 - 0x83000000
```

**3. 调 LCD 时序不重编 dtb**

```text
=> ext4load mmc 0:1 0x83000000 /boot/imx6ull-alientek-mini-4.3.dtb
=> fdt addr 0x83000000
=> fdt print /panel
=> fdt set /panel width <800>
=> bootz 0x82000000 - 0x83000000
```

**4. 扫 I2C 总线找触摸芯片**

```text
=> i2c bus
=> i2c probe
```

期望在某个地址上看到 `gt9xx`（GT911 一般 0x5d 或 0x14）。

**5. 确认 VID/PID（fastboot 认不到设备时）**

```text
=> usb start
=> usb info
```

**6. 卡坏了，先把数据捞出来**

```text
=> ums 0 mmc 0
```

然后 PC 上会多出一个磁盘，直接 `dd` 备份。

## 为什么这几个命令没有

| 缺的命令 | 原因（不是配置写错） |
|---|---|
| `clk` | 需要 `CONFIG_CLK`（DM 时钟框架）。i.MX6ULL 有 `CLK_IMX6UL` 驱动，但主线所有 i.MX6ULL 板子都没开，时钟还是靠 `soc.c` 里的固定 PLL 配置。开了会动 UART/MMC 分频，没板实测不敢开 |
| `wdt` | 需要 `CONFIG_WDT`（uclass）。i.MX 只有老的 `IMX_WATCHDOG`（`HW_WATCHDOG`，非 DM），没有 DM 看门狗驱动 |
| `rtc` / `date` 读 RTC | 需要 `CONFIG_DM_RTC`。`drivers/rtc` 下唯一带 DM_RTC 的是 Marvell 的 `RTC_MV`，i.MX 的 SNVS RTC 只有 Linux 驱动 |
| `led` | 需要 `CONFIG_LED`，且设备树里要有 `gpio-leds` 节点；板级 dts 里没有 |
| `button` | 同上，需要 `gpio-keys` 节点 |

前三个是**上游还没驱动**，后两个是**设备树里没有对应节点**。如果哪天你要用，正确做法是先补设备树节点、再补对应 `CONFIG_*`，而不是只在片段里加一行——那会被 Kconfig 静默丢掉，`make` 还照样成功。
