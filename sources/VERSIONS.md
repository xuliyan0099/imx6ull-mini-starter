# 源码版本台账

`sources/` 下是四棵完整源码树（未压缩、无 `.git`），构建时**不下载、不解压**，直接用这里的内容。

| 目录 | 版本 | 上游标识 | 来源 | 导入日期 |
|---|---|---|---|---|
| `u-boot-2026.10/` | U-Boot 2026.10 | git `d0d39264`（`v2026.10-1-gd0d39264`） | 原 `src/u-boot` 工作树，去掉 `.git` | 2026-11-29 |
| `linux-7.3.6/` | Linux 7.3.6 | 顶层 `Makefile`: VERSION 7 / PATCHLEVEL 3 / SUBLEVEL 6 | 官方 `linux-7.3.6.tar.xz` 解出 | 2026-11-29 |
| `busybox-1.38.0/` | BusyBox 1.38.0 | 顶层 `Makefile`: VERSION 1 / PATCHLEVEL 38 / SUBLEVEL 0 | 官方 `busybox-1.38.0.tar.bz2` 解出 | 2026-11-29 |
| `lvgl-9.6.0/` | LVGL 9.6.0 | `include/lvgl/lv_version.h` | 官方 v9.6.0 tag 源码 | 2026-11-29 |

## 校验方式

```bash
bash tools/01-check-sources.sh    # 检查四棵树的关键文件与版本号是否与上表一致
```

## 约定

1. **不改动 `sources/`**。板级差异一律写在 `board/`，构建时复制/覆盖到源码树对应的临时位置（见 `tools/` 脚本）。
2. 需要升级版本时，整棵替换目录并同步更新本文件与 `tools/01-check-sources.sh` 里的版本断言。
3. 源码树里不允许出现 `.git`、`.config`、`*.o`、`*.dtb` 等生成物——这是"清爽"的底线。
