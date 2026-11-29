# 12 · 多仓与 repo

这个工程有两套用法，**同一份代码**：

| 用法 | 场景 | 怎么做 |
|---|---|---|
| 单仓（默认） | 你自己学习、改板级文件、出镜像 | clone 一个仓库，`bash tools/build-all.sh` |
| 多仓（repo） | 想单独更新某一棵上游源码树、想锁版本、想并行管理四棵树 | `repo init` + `repo sync`，四棵树各自独立 `git log` |

单仓仓库本身就够用——`.git` 里已经有 2 GB 的全部源码。多仓是给"要长期跟进上游"准备的。

## 一、五个仓库分别是什么

| 仓库 | 内容 | 体积 |
|---|---|---|
| `imx6ull-mini-starter` | **manifest 仓库**：`default.xml` + `board/` + `tools/` + `docs/` + `app/` | 约 3 MB |
| `imx6ull-mini-starter-uboot` | U-Boot 2026.10 源码树（仓库根 = 源码树根） | 252 MB |
| `imx6ull-mini-starter-linux` | Linux 7.3.6 源码树 | 1.6 GB |
| `imx6ull-mini-starter-busybox` | BusyBox 1.38.0 源码树 | 10 MB |
| `imx6ull-mini-starter-lvgl` | LVGL 9.6.0 源码树 | 186 MB |

四棵源码树是**上游 tag 发布包的逐字节拷贝**，唯一多出来的东西是根目录一个 `.gitattributes`：

```
* -text
```

这一行锁死"不做任何行尾与编码转换"。少了它，Windows 上 clone 会把 shell 脚本的 LF 变成 CRLF，`make` 立刻报 `missing separator`、`configure` 报 `bad interpreter`——这是跨平台搞内核构建最常见的翻车点。

## 二、repo 能干什么

`repo` 是 Google 为 Android 写的一个 Python 脚本，就干两件事：

1. 读一份 XML 清单（`default.xml`），知道"哪个仓库放在哪个目录、跟哪个分支"
2. 批量为每个仓库执行 `git clone` / `git fetch` / `git checkout`，外加 `repo status`、`repo forall` 这类跨仓库批量命令

它不替代 git，也不改变内容——**它只是一个批量 git 的前端**，加一个 `.repo/` 目录存放元数据。

## 三、怎么用（Linux / macOS / WSL）

```bash
# 1. 拿到 manifest 仓库（它同时就是工程骨架）
git clone git@github.com:xuliyan0099/imx6ull-mini-starter.git work
cd work

# 2. 初始化 repo，让它读 default.xml
repo init -u git@github.com:xuliyan0099/imx6ull-mini-starter.git -b main

# 3. 拉四棵源码树到 sources/ 下
repo sync -c -j4
```

三步之后目录长这样，和单仓版**完全一致**，四篇构建文档直接照做：

```
work/
├── .repo/                      ← repo 的元数据（不需要管它）
├── default.xml                 ← 清单
├── board/ tools/ docs/ app/    ← 来自 starter 仓库
└── sources/
    ├── u-boot-2026.10/         ← 独立仓库
    ├── linux-7.3.6/            ← 独立仓库
    ├── busybox-1.38.0/         ← 独立仓库
    └── lvgl-9.6.0/             ← 独立仓库
```

`repo sync` **不会**覆盖 starter 自己的文件，因为它只往 manifest 里写明的 `path` 里放东西。

### 常用命令

```bash
repo status                      # 五个仓库各自有几个改动，一眼看完
repo forall -c 'git log --oneline -1'   # 每棵树当前在哪个提交
repo start mydev --all           # 五个仓库统一开分支 mydev（改代码前先做这步）
repo upload                      # 推到 Gerrit（本项目用 GitHub PR，用不上）
repo info                        # 看 manifest 分支、当前分支、每个仓库的路径
```

## 四、怎么换 HTTPS / 怎么锁版本

**换 HTTPS**（SSH 22 端口被墙时）：编辑 `default.xml` 里 `<remote>` 的 `fetch`：

```xml
<remote name="github" fetch="https://github.com/xuliyan0099" />
```

**锁版本**：`revision="main"` 是"跟分支"，不适合复现。要精确复现某次编译，把四个 `<project>` 改成提交号：

```xml
<project name="imx6ull-mini-starter-linux" path="sources/linux-7.3.6"
         revision="3f1c9a7b2e8d4c5f6a7b8c9d0e1f2a3b4c5d6e7f" />
```

`repo manifest -r -o pinned.xml` 能自动生成这份"当前各仓提交"的钉死清单，比手抄省事。

## 五、Windows 上怎么跑

`repo` 官方只支持 POSIX 环境。Windows 上两条路：

1. **WSL（推荐）**——本机已装 `Ubuntu-24.04`：
   ```powershell
   wsl -d Ubuntu-24.04
   sudo apt install -y repo     # 或按官方脚本装到 ~/bin/repo
   ```
   然后把工程放在 WSL 自己的文件系统里（`~/work`）。**不要放在 `/mnt/d`**：15 万个文件跨 9p 文件系统，`repo sync` 和 `make` 会慢一个数量级。

2. **Git Bash**——把 `repo` 脚本放进 `~/bin`，`chmod +x`。能用，但符号链接与文件权限行为不完整，遇到 `repo sync` 报 `Invalid argument` 基本就是这个原因。

纯 Windows 下不想装 repo 也没关系：直接 `git clone` 四个仓库到 `sources/` 对应目录，效果一模一样：

```powershell
$s = 'D:\Workspace\IMX6ULL\01_Projects\imx6ull-mini-starter\sources'
git clone git@github.com:xuliyan0099/imx6ull-mini-starter-uboot.git   "$s\u-boot-2026.10"
git clone git@github.com:xuliyan0099/imx6ull-mini-starter-linux.git   "$s\linux-7.3.6"
git clone git@github.com:xuliyan0099/imx6ull-mini-starter-busybox.git "$s\busybox-1.38.0"
git clone git@github.com:xuliyan0099/imx6ull-mini-starter-lvgl.git    "$s\lvgl-9.6.0"
```

## 六、坑

| 现象 | 原因 | 处理 |
|---|---|---|
| `repo: command not found` | 没装 / 不在 PATH | `~/bin` 加进 PATH，或 `apt install repo` |
| `repo init` 卡住或报 SSL | 到 GitHub 的 443 不通 | 用 SSH 的 `fetch`（默认就是），必要时换网络 |
| `repo sync` 很慢 | 工程在 `/mnt/d` 或 Windows 盘上 | 搬进 WSL 原生文件系统 |
| `sources/*` 被 starter 仓库当成未跟踪 | 它们是独立仓库 | 已在 `.gitignore` 里排除，`git status` 不会脏 |
| 改了 `sources/` 里的文件，`repo sync` 后被冲掉 | 没先 `repo start` 开分支 | 动代码前先 `repo start 名字 --all` |
| 想在 `sources/` 里用 `git log` | 每个目录本来就是独立 git 仓库 | 直接进目录 `git log` 即可 |

## 七、为什么不干脆只用单仓

单仓的优点你已经享受到了：**一次 clone，断网就能编**。

多仓的代价是"要 clone 五次、要记 manifest"，换来的是：

- 只改内核时，`cd sources/linux-7.3.6 && git commit && git push` 只推 1.6 GB 那棵树，不碰另外三个
- 想换 U-Boot 版本，改 manifest 一行 `revision`，其余不动
- 别人只想看板级适配，clone 3 MB 的 starter 就够，不用拖 2 GB

所以本工程的做法是**两份都保留**：单仓照旧能编能跑，多仓是备用通道，manifest 与单仓内容始终指向同一批提交。
