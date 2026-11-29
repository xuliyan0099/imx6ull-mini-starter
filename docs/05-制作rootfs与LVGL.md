# 05 制作 rootfs 与 LVGL

## 这一步要达成什么

做出一个能当根文件系统的目录树，打包成 `rootfs.tar.bz2`；里面有一个静态链接的 `lvgl_demo`，开机能自己在屏上画出仪表盘。

## 造一个 rootfs 到底在做什么

Linux 启动时最后一句话是"挂根文件系统"。内核需要从这个文件系统里找到 `/sbin/init`，然后这个世界就交给用户态了。最小可用的 rootfs 只需要三样东西：

1. **一个 init** —— BusyBox 当 PID 1
2. **常用命令** —— BusyBox 的 300 多个 applet（ls、cat、mount、ifconfig…）
3. **启动脚本** —— `inittab` 决定开几个 shell，`rcS` 决定挂什么、起什么

本工程**不用 systemd、不用 udev**，用 BusyBox 自带的 `mdev` 处理热插拔。这样整个 rootfs 才几 MB。

## 关键决策：为什么全静态

| 方案 | 结果 |
|---|---|
| 动态链接 | rootfs 里要带 `ld-linux-armhf.so.3`、`libc.so.6`、`libm.so.6`…少一个就 `error while loading shared libraries` |
| **静态链接** | 每个程序自带 libc，rootfs 里**一个 `.so` 都不用**，拷到哪儿都能跑 |

代价是体积：BusyBox 从 400 KB 变成 1.2 MB，`lvgl_demo` 从 450 KB 变成 850 KB。换来的是一整类新手坑直接消失，值得。

`board/busybox/busybox.config` 里这两行是硬的：

```
CONFIG_STATIC=y
CONFIG_STATIC_LIBGCC=y
```

## 照着敲

### 1. 编 BusyBox 并铺 rootfs

```bash
bash tools/build-rootfs.sh
```

脚本做的事：

1. `cp -a sources/busybox-1.38.0 build/busybox-src`（**在副本里编，不污染源码树**）
2. 拷 `busybox.config` 进副本，`yes "" | make oldconfig` 补齐新符号
3. `make HOSTCC=gcc CC=arm-linux-gnueabihf-gcc`
4. `make CONFIG_PREFIX=build/rootfs install` → 装进 `build/rootfs`
5. 铺 `board/rootfs/etc/` 下的 `inittab`、`fstab`、`profile`、`init.d/rcS`
6. `ln -sf /bin/busybox sbin/init`
7. 把 `out/zImage`、`out/*.dtb`、`out/lvgl_demo` 放进 rootfs 对应位置
8. 打包 `out/rootfs.tar.bz2`

### 2. 编 LVGL 仪表盘

```bash
bash tools/build-lvgl.sh
```

它把 `app/lvgl/` 拷到 `build/lvgl-app`，然后：

```bash
make LVGL_DIR=$ROOT/sources/lvgl-9.6.0 \
     CC=arm-linux-gnueabihf-gcc \
     STRIP=arm-linux-gnueabihf-strip static
```

注意 `LVGL_DIR` 指向 `sources/lvgl-9.6.0`——LVGL 本体不复制，直接用源码树里那份。

## 启动脚本长什么样

`board/rootfs/etc/inittab`：

```text
::sysinit:/etc/init.d/rcS
::respawn:-/bin/sh          # 串口登录（ttymxc0 由内核 console= 指定）
::askfirst:-/bin/sh
::ctrlaltdel:/sbin/reboot
::shutdown:/bin/umount -a -r
```

`board/rootfs/etc/init.d/rcS` 干四件事：

1. `mount -a` 按 fstab 挂 proc/sysfs/tmpfs
2. `mdev -s` 扫描 `/sys` 生成 `/dev` 节点（**没有 udev 就靠它**）
3. `echo 0 > /sys/class/graphics/fbcon/cursor_blink` 关掉控制台光标闪烁（不然会盖在 LVGL 画面上）
4. 后台起 `lvgl_demo`，把 stdout 重定向到 `/dev/null`

## ✅ 自检

**1. rootfs 里没有动态库（这是静态链接的证据）**

```bash
find build/rootfs -name '*.so*' | head
```

期望：**没有任何输出**。

**2. lvgl_demo 是静态 ARM 程序**

```bash
file out/lvgl_demo
```

期望看到（关键在 `statically linked` 和 `ARM`）：

```
out/lvgl_demo: ELF 32-bit LSB executable, ARM, EABI5 version 1 (SYSV),
statically linked, with debug_info, not stripped
```

**3. 包里的文件齐了**

```bash
tar -tjf out/rootfs.tar.bz2 | grep -E 'sbin/init|boot/zImage|lvgl_demo|etc/inittab'
```

期望四行都在。

## 卡住了看这里

**`/bin/sh: can't access tty; job control turned off`**
正常提示，不是错误。BusyBox 的 shell 在串口下没有 tty 作业控制。想消掉就在 `inittab` 里把 `::respawn:-/bin/sh` 改成 `ttymxc0::respawn:-/bin/sh`。

**开机后屏幕上没有画面，但串口能登录**
按顺序查：

```bash
ls -l /dev/fb0                     # 没有 → 内核 DRM_MXSFB 没生效
cat /sys/class/graphics/fb0/name   # 应该是 mxsfb-drm
./usr/bin/lvgl_demo                # 手工跑，看报什么错
```

**`error while loading shared libraries: libm.so.6`**
说明某个二进制不是静态编的。查：

```bash
arm-linux-gnueabihf-readelf -d out/lvgl_demo | head
```

正常应该只有 `(NEEDED)` 零项。有的话回去看 `app/lvgl/Makefile` 里 `static` 目标是否真的带上了 `-static`。

**BusyBox 编出来 3 MB 多**
`CONFIG_STATIC` 开了但没 strip。脚本里 `make install` 之后不带 strip 是对的（省时间），最终镜像会小一些；要看真实大小用 `arm-linux-gnueabihf-strip build/rootfs/bin/busybox` 之后再 `ls -l`。

**`make oldconfig` 一直问问题**
`yes "" |` 就是喂空回答（取默认值）。如果卡住说明 stdin 被占用了，检查有没有在交互终端里跑。
