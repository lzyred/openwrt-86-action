# openwrt-86-action

[![LEDE x86-64](https://github.com/lzyred/openwrt-86-action/actions/workflows/firmware.yml/badge.svg)](https://github.com/lzyred/openwrt-86-action/actions/workflows/firmware.yml)
[下载固件](https://github.com/lzyred/openwrt-86-action/releases) · [构建记录与手动触发](https://github.com/lzyred/openwrt-86-action/actions/workflows/firmware.yml)

基于 coolsnowwolf/lede 的 x86-64 Generic 软路由固件。首次推送到 main 时按仓库的 feeds.lock 全新构建。之后按季度编译，并检查选定外部插件的变化。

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

每次 Actions 发布前在无外网的 Docker 容器中用 QEMU 的 SeaBIOS 和 OVMF 引导两份 VMDK，临时写入层会随虚拟机退出而丢弃。检查 LAN 地址和 LuCI 登录页。此项不覆盖 VMware 实际虚拟硬件、WAN 拨号与代理转发。本地可运行 `bash ci/verify-vm.sh output/版本目录`，参数是含两份 VMDK 和 router.conf 的目录。

## 调度与依赖版本

| 入口 | 行为 |
| --- | --- |
| 每季度 | 1、4、7、10 月 1 日台北时间 08:17 启动，即 UTC 00:17。插件未变化也构建。 |
| 轮询 | 每 6 小时的第 37 分钟检查一次。只有监测目录内容变化才构建。 |
| 手动 manual | 检查上游并强制执行一次全新构建。 |
| 手动 locked | 使用当前 main 的 feeds.lock，适合重建已知版本。 |
| 手动 poll | 立即执行一次目录检查。 |
| 推送 feeds.lock 或 .github/workflows/firmware.yml | 在 main 按提交的锁文件构建。单独改配置后可用 manual 或 locked 触发。 |

在 Actions → LEDE x86-64 → Run workflow 选 main 和模式。定时任务可能排队。GitHub 可能在公共仓库连续 60 天无活动后停用定时任务，可在 Actions 中重新启用。

[监测目录](ci/watch.json) 包括 LuCI openwrt-25.12 的 HomeProxy、DDNS、KMS、Argon、luci-base，以及 packages 默认分支的 sing-box、ddns-scripts、vlmcsd、Go 构建支持。比较的是 Git 目录树，涵盖添加、删除和修改。LEDE 主仓库内的依赖随主源码固定。外部插件自己的上游发布只有反映到这些软件源目录时才触发。

首次使用 [feeds.lock](feeds.lock) 和 [本地上一版清单](ci/baseline.manifest)。以后以最近一次正式发布的 lede-x86-* 附件为基线。检测到相关变化时，整个受影响的软件源前进到本次检查的提交，其他源沿用基线。共同仓库中的其他软件包也可能更新。发布后下轮读取新基线，构建失败时下轮继续比较。locked 发布也会成为新基线。要刷新全部软件源，更新 feeds.lock 并推送。

## 从零构建与验收

每次云端编译使用独立 ubuntu-24.04 runner，以 --pull --no-cache 创建 Debian 编译镜像。容器以普通用户运行，源码、下载、工具链和产物从空目录开始，禁用 ccache。仅在任务间传递版本计划和待发布文件。预留至少 32 GiB 可用磁盘，最长 355 分钟。资源不足时检查 build-log 和 runner 磁盘用量。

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
python3 ci/plan.py poll plan
```

Mac 上的 first-build.sh 和 rebuild.sh 保留原有 Docker 命名卷，供本地增量开发。云端工作流通过 ci/build.sh 创建独立环境。本地配置检查可用 CHECK_ONLY=1 bash first-build.sh。已存在的本地卷会校验其中的版本锁，使用不同锁定版本时应选用独立的工作卷。
