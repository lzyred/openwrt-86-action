# openwrt-86-action

[![LEDE x86-64](https://github.com/lzyred/openwrt-86-action/actions/workflows/firmware.yml/badge.svg)](https://github.com/lzyred/openwrt-86-action/actions/workflows/firmware.yml)
[下载固件](https://github.com/lzyred/openwrt-86-action/releases) · [构建记录与手动触发](https://github.com/lzyred/openwrt-86-action/actions/workflows/firmware.yml)

基于 coolsnowwolf/lede 的 x86-64 Generic 软路由固件。首次推送到 main 时按仓库的 feeds.lock 全新构建。之后按季度编译，并检查选定外部插件的变化。

## 选镜像与本地编译

云端固件见上方「下载固件」。本地编译后打开 `output/latest/`，用下表中的文件尾缀选择镜像。

| 启动方式 | 实机写盘 | 虚拟机挂载 |
| --- | --- | --- |
| UEFI | `combined-efi.img.gz` | `combined-efi.vmdk` |
| 传统 BIOS | `combined.img.gz` | `combined.vmdk` |

在 Mac 上启动 Docker Desktop，进入仓库目录后，按需运行：

```bash
CHECK_ONLY=1 bash first-build.sh  # 仅预检，结果写入 output/preflight/
bash first-build.sh               # 首次完整构建
bash rebuild.sh                   # 后续增量构建
bash ci/verify-vm.sh output/latest # 验证本地两份虚拟磁盘
```

本地构建通过包清单、分区、镜像和 SHA-256 验证后，`output/latest` 会指向新的时间戳目录。预检和编译失败都保留原来的指向。虚拟机启动测试单独运行。首次成功构建前没有这个链接。

## 固件配置

- [LEDE x86-64-2026.12.20-4.1](https://github.com/coolsnowwolf/lede/tree/x86-64-2026.12.20-4.1)，构建前核对完整提交号。更新主源码需要同步修改 first-build.sh 和 rebuild.sh 的版本检查。
- 简体中文 LuCI、Argon、HomeProxy + sing-box、阿里云 DDNS、vlmcsd。节点、域名、密钥由部署者配置。
- 新装 LAN 默认为 192.168.2.1/24，root 初始密码留空。首次用网线直连管理电脑，设置密码后再接入其他设备。保留配置升级会沿用已有网络设置。
- 内核分区 128 MiB，根分区 2048 MiB，GRUB 等待 3 秒。UEFI 使用 combined-efi.img.gz，传统 BIOS 使用 combined.img.gz。建议使用至少 4 GiB 的目标盘。升级前核对 partitions.txt，分区布局变化可能整盘写入，请备份同盘数据。

## 用 VMware 验证固件

下载一份独立的虚拟磁盘，创建 x86-64 Linux 虚拟机，选择「使用现有虚拟磁盘」。无需解压 VMDK。保留原文件，给每台虚拟机单独复制一份。

| 虚拟机固件 | 磁盘文件末尾 |
| --- | --- |
| UEFI，关闭 Secure Boot | combined-efi.vmdk |
| 传统 BIOS | combined.vmdk |

建议 2 vCPU、1 GiB 内存、两块 E1000 网卡。首次启动先让两个网口各接一个独立的隔离虚拟交换机，避免 DHCP 和现有路由冲突。管理电脑接 LAN，在串口或控制台执行 `ip -4 addr show br-lan` 核对地址，访问 http://192.168.2.1 并设置密码。确认端口后再将 WAN 接到 NAT 网络。

每次 Actions 发布前在无外网的 Docker 容器中用 QEMU 的 SeaBIOS 和 OVMF 引导两份 VMDK，临时写入层会随虚拟机退出而丢弃。检查 LAN 地址和 LuCI 登录页。此项不覆盖 VMware 实际虚拟硬件、WAN 拨号与代理转发。要复测历史版本，把命令中的 `output/latest` 换成含两份 VMDK 和 `router.conf` 的时间戳目录。

## 定时重启

新装后在 **系统 → 定时重启**（`admin/system/autoreboot`）添加计划。默认计划关闭，按需要启用并核对路由器时区。保留配置升级可能迁移旧计划，升级前检查已有任务。插件源码目录由 [ci/watch.json](ci/watch.json) 监测。发布时检查插件包及简体中文包，虚拟机启动验收检查菜单文件、服务脚本和默认关闭状态。

## 调度与依赖版本

| 入口 | 行为 |
| --- | --- |
| 每季度 | 1、4、7、10 月 1 日台北时间 08:17 启动，即 UTC 00:17。插件未变化也构建。 |
| 轮询 | 每 6 小时的第 37 分钟检查一次。只有监测目录内容变化才构建。 |
| 手动 manual | 检查上游并强制执行一次构建，缓存另选。 |
| 手动 locked | 使用当前 main 的 feeds.lock，适合重建已知版本。 |
| 手动 poll | 立即执行一次目录检查。 |
| 推送 feeds.lock 或 .github/workflows/firmware.yml | 在 main 按提交的锁文件构建。单独改配置后可用 manual 或 locked 触发。 |

在 Actions → LEDE x86-64 → Run workflow 选 main 和模式。定时任务可能排队。GitHub 可能在公共仓库连续 60 天无活动后停用定时任务，可在 Actions 中重新启用。

[监测目录](ci/watch.json) 包括 LuCI openwrt-25.12 的 HomeProxy、DDNS、KMS、Argon、luci-base，以及 packages 默认分支的 sing-box、ddns-scripts、vlmcsd、Go 构建支持。比较的是 Git 目录树，涵盖添加、删除和修改。LEDE 主仓库内的依赖随主源码固定。外部插件自己的上游发布只有反映到这些软件源目录时才触发。

首次使用 [feeds.lock](feeds.lock) 和 [本地上一版清单](ci/baseline.manifest)。以后以最近一次正式发布的 lede-x86-* 附件为基线。检测到相关变化时，整个受影响的软件源前进到本次检查的提交，其他源沿用基线。共同仓库中的其他软件包也可能更新。发布后下轮读取新基线，构建失败时下轮继续比较。locked 发布也会成为新基线。要刷新全部软件源，更新 feeds.lock 并推送。

## 本地与 Actions 缓存

本地 Docker 默认复用原有工作卷。用 `BUILD_PROFILE` 给不同配置的源码树、工具链和中间产物分卷；它只选择工作卷，实际配置仍读取当前仓库的 `clean.diffconfig` 和 `router.conf`。同一配置微调插件时可继续使用同一个卷。切换内核、源码、工具链或软件源锁时建议使用全新的卷名；已有卷与仓库锁不同时会中止。不要并发运行同一个本地容器。

```bash
# 以下会执行实际编译。示例使用名为 home 的独立工作卷。
USE_DOCKER=1 BUILD_PROFILE=home BUILD_CACHE=ccache bash first-build.sh
USE_DOCKER=1 BUILD_PROFILE=home BUILD_CACHE=ccache bash rebuild.sh
```

本地 `BUILD_CACHE=off`（默认）保留原有增量工作卷，`ccache` 额外启用 LEDE 的 C/C++ 编译缓存，容量目标 2 GiB。首次填充需要时间，增量构建时若 make 已跳过未变化的软件包，ccache 可加速的步骤会较少。不同卷不共享工作目录。本地与 GitHub 之间不传缓存。

云端构建计划和缓存独立选择。只有手动 Run workflow 可以通过 `cache_mode` 选择缓存，定时检查、季度构建和 push 仍固定为 `off`。

| 云端模式 | 可复用内容 | 建议场景 |
| --- | --- | --- |
| `off`（默认） | 不恢复缓存 | 定期验证、排除缓存影响 |
| `downloads` | `dl/` 源码下载包，按系统和架构回退查找，沿用 LEDE 下载校验 | 不同插件组合或软件源版本 |
| `ccache` | 下载包及最多约 2 GiB 的 C/C++ 编译缓存；仅在同一 runner 系统、架构、Dockerfile、主源码入口和软件源锁范围内尝试跨配置命中 | 同源、同工具链下微调包选择 |

缓存键使用实际计划的 `plan/feeds.lock`。即使命中缓存，也要重新获取源码和软件源、生成配置并验收四份镜像。不会上传 `build_dir`、`staging_dir`、整个源码树、固件或部署凭证作为缓存。手动选择 `ccache` 会在临时配置中启用 `CONFIG_DEVEL` 与 `CONFIG_CCACHE`，以 Release 的 `config.full` 为准。缓存命中与节省时间需结合实际构建日志判断。

## 从零构建与验收

每次云端编译使用独立 ubuntu-24.04 runner，以 --pull --no-cache 创建 Debian 编译镜像。容器以普通用户运行，默认从空目录开始并禁用 ccache。任务间传递版本计划和待发布文件。预留至少 32 GiB 可用磁盘，最长 355 分钟。资源不足时检查 build-log 和 runner 磁盘用量。

构建任务只读仓库。独立发布任务使用内置 GITHUB_TOKEN 创建 Release，无需提供个人令牌。请在仓库允许 GitHub Actions 运行和发布 Release。发布前检查展开配置、软件包、两份 IMG 和两份 VMDK、分区表、gzip 完整性及 SHA-256。发布附件含 config.full、clean.diffconfig、router.conf、feeds.lock、软件包清单和 packages.diff。下载全部附件后在同一目录运行：

```bash
sha256sum -c sha256sums
# macOS 可用 shasum -a 256 -c sha256sums
```

校验通过后仍需上机验证引导、网口和网络服务。仓库及附件公开，请勿把密码、订阅链接、AccessKey 或私钥写入配置。

## 本地维护

修改 [clean.diffconfig](clean.diffconfig) 和 [router.conf](router.conf)。在仓库根目录检查计划：

```bash
python3 -m unittest discover -s ci
mkdir -p output
python3 ci/plan.py poll output/plan
```

| 位置 | 用途 |
| --- | --- |
| [first-build.sh](first-build.sh)、[rebuild.sh](rebuild.sh) | 本地入口。macOS 默认走 Docker，Linux 可设置 `USE_DOCKER=1`。保留命名卷用于增量编译，变更锁版本时需独立工作卷。 |
| [scripts/](scripts/) | Docker 启动、固件定制和镜像校验脚本。 |
| [ci/](ci/) | 软件源监测、全新编译、导出和虚拟机启动验收。 |
| `output/时间戳-提交号/` | 本地历史版本。进入具体目录运行 `shasum -a 256 -c sha256sums`。 |
| `output/logs/`、`output/archive/` | 本地日志和早期构建归档。 |
| `plan/`、`ci-out/`、`release/` | Actions 运行时生成的临时目录。手动模拟流水线前，请将上次的目录移走。 |

本地 `output/` 和流水线临时目录由 Git 忽略，克隆仓库后需要自行构建或从 Releases 下载。
