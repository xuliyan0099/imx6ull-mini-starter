# 09 网络启动（TFTP + NFS）

## 这一步要达成什么

不烧卡也能反复试内核：板子通过 TFTP 从 PC 取 zImage，通过 NFS 挂根文件系统。改一行内核代码，编完重启就能看到效果，比每次做整盘镜像快得多。

## 前提

- 板子和 PC 在同一网段，网线直连或走同一个交换机
- PC 是 Linux（NFS 服务端在 Linux 上最省事）
- 08 篇已经跑通串口和 SD 卡启动

## 网络规划（下面所有地址都按这张表核对）

| 角色 | 地址 |
|---|---|
| PC（TFTP/NFS 服务器） | 192.168.1.100 |
| 板子 | 192.168.1.50 |
| 网关 | 192.168.1.1 |

先把 PC 的地址设成 192.168.1.100（或用你现有的地址，后面命令里替换掉）。

## 照着敲

### 1. 搭 TFTP 服务器

```bash
sudo apt install tftpd-hpa
sudo mkdir -p /srv/tftp && sudo chmod 777 /srv/tftp
sudo cp out/zImage out/imx6ull-alientek-mini-4.3.dtb /srv/tftp/
```

`/etc/default/tftpd-hpa` 改成：

```
TFTP_USERNAME="tftp"
TFTP_DIRECTORY="/srv/tftp"
TFTP_ADDRESS="0.0.0.0:69"
TFTP_OPTIONS="--secure --create"
```

```bash
sudo systemctl restart tftpd-hpa
```

### 2. 搭 NFS 服务器

```bash
sudo apt install nfs-kernel-server
sudo mkdir -p /srv/nfs/rootfs
sudo tar -xjf out/rootfs.tar.bz2 -C /srv/nfs/rootfs
```

`/etc/exports` 加一行：

```
/srv/nfs/rootfs 192.168.1.0/24(rw,sync,no_root_squash,no_subtree_check)
```

```bash
sudo exportfs -ra
sudo systemctl restart nfs-kernel-server
```

`no_root_squash` 别省：rootfs 里有 `sbin/init` 这些 root 拥有的文件，不加这个参数板子上会各种权限错。

### 3. 在 U-Boot 里配网络

先确认网口通了：

```text
=> setenv ipaddr 192.168.1.50
=> setenv serverip 192.168.1.100
=> ping 192.168.1.100
```

看到 `host 192.168.1.100 is alive` 就对了。不通先 `mii info` 看 PHY 状态。

### 4. 走一次 TFTP + NFS 启动

```text
=> tftpboot 0x82000000 zImage
=> tftpboot 0x83000000 imx6ull-alientek-mini-4.3.dtb
=> setenv bootargs console=ttymxc0,115200 root=/dev/nfs rw nfsroot=192.168.1.100:/srv/nfs/rootfs,tcp ip=192.168.1.50:192.168.1.100:192.168.1.1:255.255.255.0::eth0:off
=> bootz 0x82000000 - 0x83000000
```

`nfsroot=...,tcp` 里的 `tcp` 建议保留：老式 UDP NFS 在某些交换机上会卡。

### 5. 固化成 bootmenu 的一项

把它写进环境变量，以后一句 `run netboot` 就能起：

```text
=> setenv netboot 'setenv ipaddr 192.168.1.50; setenv serverip 192.168.1.100; tftpboot 0x82000000 zImage; tftpboot 0x83000000 imx6ull-alientek-mini-4.3.dtb; setenv bootargs console=ttymxc0,115200 root=/dev/nfs rw nfsroot=192.168.1.100:/srv/nfs/rootfs,tcp ip=192.168.1.50:192.168.1.100:192.168.1.1:255.255.255.0::eth0:off; bootz 0x82000000 - 0x83000000'
=> saveenv
```

## ✅ 自检

```text
=> dhcp            # 或者手工 setenv ipaddr 后 ping
=> ping 192.168.1.100
=> tftpboot 0x82000000 zImage
```

期望看到进度条和最终一行 `Bytes transferred = xxxxxxx`。

进了 Linux 之后：

```sh
mount | grep nfs
# 192.168.1.100:/srv/nfs/rootfs on / type nfs
```

## 卡住了看这里

**`ping` 报 `ARP Retry count exceeded`**
四个原因：① `serverip` 和 PC 实际地址不一致；② 网线插的是百兆口但交换机只有千兆协商失败；③ PC 防火墙挡了 ARP；④ 板子和 PC 不在同一网段（子网掩码不是 255.255.255.0 时尤其容易错）。

**`TFTP error: 'File not found' (1)`**
TFTP 根目录不含那个文件。注意 `tftpd-hpa` 的根目录是 `TFTP_DIRECTORY` 指定的，不是你 `cd` 到的地方。

**`VFS: Unable to mount root fs via NFS`**
NFS 导出没生效。PC 上验一下：

```bash
showmount -e localhost
```

没看到 `/srv/nfs/rootfs` 就是 `/etc/exports` 写完没 `exportfs -ra`。

**挂上 NFS 但启动卡在 `Run /sbin/init`**
rootfs 里的 `sbin/init` 软链接断了（指向 `/bin/busybox`，但 NFS 里没这个文件），或者权限不对。PC 上查：

```bash
ls -l /srv/nfs/rootfs/sbin/init /srv/nfs/rootfs/bin/busybox
```

**每次改内核都要重做镜像太慢**
这正是这篇文档存在的理由。日常开发就走 NFS 根，只有验收定型时才做整盘镜像。
