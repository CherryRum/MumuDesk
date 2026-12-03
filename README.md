# MumuDesk

一个中文 macOS 菜单栏工具。点咖啡杯控制 MacBook 合盖后是否继续运行，按 **⌃⌥V** 找回最近复制的文字、链接、图片和文件。

[下载 v0.1.1 · Apple Silicon](https://github.com/CherryRum/MumuDesk/releases/download/v0.1.1/MumuDesk-0.1.1-arm64.dmg) · [所有版本与校验文件](https://github.com/CherryRum/MumuDesk/releases)

## 安装

支持 macOS 13 及以上。首版安装包为 arm64，在 macOS 15.7.5 上验证。打开 DMG，将 MumuDesk 拖入“应用程序”并启动，图标出现在右上角。此版使用本地临时签名，未经 Apple 公证。首次启动若被系统拦截，核对下载来源后，可在“系统设置 → 隐私与安全性”中选择“仍要打开”，也可以从源码构建。

## 合盖

左键点咖啡杯切换。实心表示开启合盖继续运行，空心表示允许正常休眠。右键或按住 Control 点图标打开菜单。

首次点击咖啡杯时，macOS 会弹出系统授权框。在框内输入管理员密码并确认，MumuDesk 会完成本次切换。取消后可随时再点。密码由 macOS 处理，已有授权的账户可以直接切换。授权过程安装一条当前用户专用的 sudoers 规则，只允许以 root 身份执行以下两个命令。剪贴板可以独立使用。

```sh
/usr/bin/pmset -a disablesleep 1
/usr/bin/pmset -a disablesleep 0
```

这是全局电源设置，电池供电也会生效。收进包前请关掉开关。正常退出会恢复本应用首次切换前的状态。如果应用被强制退出，系统可能继续保持清醒，下次启动时会尝试恢复。可用 `pmset -g` 查看 `SleepDisabled`，也可用 `sudo pmset -a disablesleep 0` 手动恢复正常休眠。

## 剪贴板

- **打开与粘贴**。按 Control + Option + V，输入关键字，使用方向键选择，按回车或双击。需要直接粘贴时，在“设置 → 授权直接粘贴”中开启辅助功能。未授权时，选中的内容会复制回系统剪贴板，回原应用按 ⌘V 即可。
- **记录与保留**。启动后记录新复制的内容，默认保留 7 天，可改为 1–90 天。缩短期限会立即触发清理。启动、唤醒、打开历史和运行期间每小时也会清理。菜单支持暂停和清空，历史面板支持删除单条。
- **图片与文件**。图片保存在数据库中，打开历史时按需生成缩略图。使用 PixPin 时请选择“复制”，或启用其“贴图并复制到剪贴板”选项。文件和文件夹只存路径，可一次找回多个文件。原件移动或删除后会提示重新复制。支持 PNG、TIFF、JPEG 和 GIF，单条图像或纯文本上限为 32 MiB。
- **快捷键与启动**。右键 → 设置，可调整保留天数、快捷键和登录启动。新快捷键被占用时会提示，原快捷键继续可用。

历史仅存于当前用户的 `~/Library/Application Support/MumuDesk/History.sqlite3`。程序跳过标记为敏感或临时的剪贴板内容。普通应用复制的未标记密码会按普通文本处理，需要时可先暂停记录。应用每约半秒检查系统剪贴板的变化计数，内容改变才读取，极短时间内的多次复制可能仅记录最后一次。

## 本机实测

v0.1.0 在 macOS 15.7.5、Apple Silicon 上的优化构建测量结果如下。安装版开启剪贴板记录、菜单关闭时，`footprint` 报告的物理内存占用约 **12.0 MiB**。10 秒内每 2 秒用 `ps` 采样，6 个空闲 CPU 读数均为 **0.0%**。

另用独立测试进程和命名剪贴板创建 20 条 640 × 400 PNG 记录。打开面板前、浏览图片时、选择图片关闭面板后的 footprint 分别为 **10.9、27.2、26.7 MiB**。这是一次样本，两个进程的基线分别测量。

自动化验证覆盖中文和链接、多文件 URL、PNG 与临时文件 URL 共存、图片从历史面板回贴、敏感类型、暂停和恢复、保留期、重启持久化、分页和快捷键冲突。合盖部分验证了真实系统状态读取、中文授权入口，以及模拟控制器的开关与恢复。实际合盖／开盖及授权后的跨应用自动粘贴需真机交互复核。本机 PixPin 3.6.6.0 的可选命令行测试未生成截图。PNG 回贴使用生成的图片验证。

## 从源码构建

需要 macOS 和 Xcode Command Line Tools。

```sh
git clone https://github.com/CherryRum/MumuDesk.git
cd MumuDesk
./test.sh
./install.sh
```

`./build.sh` 生成当前架构的应用，`./install.sh` 安装到当前用户的“应用程序”并启动。运行 `./test.sh --benchmark` 可用独立剪贴板重现图片面板测试。已启动 PixPin 的机器还可用 `./test.sh --pixpin` 测试截取测试色块。运行 `./package.sh` 生成 DMG 和 SHA-256 校验文件。

卸载时先退出应用。若曾启用合盖授权，在删除应用前运行其 `Contents/Resources/setup-permissions.sh --remove`。可在退出前通过菜单清空历史，或退出后自行移除上述 MumuDesk 数据目录。

基于 Vedant Maurya 的 [LidAwake-Mac](https://github.com/deezeddd/LidAwake-Mac) 独立开发，保留上游 Git 历史和 MIT 署名。详见 [LICENSE](LICENSE)。
