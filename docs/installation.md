# 下载和安装

macOS 和 Windows 的安装文件见[桌面版 v1.0.10 发行页](https://github.com/bk2012023/feaulle-eqhub-fan-edition/releases/tag/v1.0.10)。Android 当前内测版为 [0.1.11](https://github.com/bk2012023/feaulle-eqhub-fan-edition/releases/tag/android-v0.1.11)。

| 系统 | 文件 | 安装方式 |
| --- | --- | --- |
| macOS 14 及以上，Apple Silicon | DMG | 打开磁盘映像，把应用拖进「应用程序」。 |
| Windows 10 / 11，x64 | Setup.exe | 先退出托盘中的旧版，运行安装程序，再从开始菜单打开。 |
| Windows 便携版，x64 | ZIP | 完整解压到固定目录，双击 `Feaulle EQHub (Fan Edition).exe`。 |
| Android 9 及以上 | [签名 APK](https://github.com/bk2012023/feaulle-eqhub-fan-edition/releases/download/android-v0.1.11/Feaulle-EQHub-FE-0.1.11-Android.apk) | 在手机上打开安装包。同签名旧版可覆盖安装。[Android 使用指南](android.md) |

桌面版从旧版升级时，先退出正在运行的客户端。macOS 请打开新安装的 `Feaulle EQHub (Fan Edition).app`，确认调音和收藏后，可移走旧版应用。

桌面版首次打开默认为深色。Android 首次打开默认黑白配色、浅色模式。「设置 → 外观」里可以切换浅色或跟随系统，升级会保留已保存的选择。

## macOS 首次打开时提示「Apple 无法验证」

v1.0.10 采用本地签名，尚未经过 Apple 公证。确认 DMG 来自本项目的 GitHub 发行页后，可在系统设置中单独允许这款应用运行。

1. 把应用从 DMG 拖到「应用程序」，再从「应用程序」双击打开。看到「未打开」或「Apple 无法验证」时，点「完成」。
2. 打开左上角的苹果菜单 ，进入「系统设置 → 隐私与安全性」（部分版本显示「隐私与安全」），向下滚动到「安全性」。
3. 找到 **Feaulle EQHub (Fan Edition)** 被阻止的提示，点「仍要打开」。如果应用旁先显示「打开」，先点它，再点「仍要打开」。按提示验证身份；若再次弹出确认框，点「打开」。

系统会记住这次选择，以后可以直接从「应用程序」打开。如果看不到对应按钮，回到「应用程序」双击一次，再立即回到设置查看。[Apple 官方操作说明](https://support.apple.com/zh-cn/102445)

## Windows 下载或打开安装程序时出现提示

v1.0.10 的 Windows 安装程序尚未签名。请从本项目发行页下载 `Feaulle-EQHub-Fan-Edition-1.0.10-Windows-x64-Setup.exe`。

1. **下载时**，如果 Edge 提示「通常不会下载」，打开下载项的「更多操作」（…），点「保留」。在确认窗口展开「删除」旁的小箭头，选「仍然保留」。部分版本用「显示更多」展开选项。[Edge 下载说明](https://learn.microsoft.com/zh-cn/deployedge/microsoft-edge-security-smartscreen)
2. **下载完成后**，在文件资源管理器中双击安装包。如果 SmartScreen 显示「Windows 已保护你的电脑」，点「更多信息」（More info），核对文件名，再点「仍要运行」（Run anyway）。
3. **进入安装向导后**，按提示完成安装，再从开始菜单打开 **Feaulle EQHub (Fan Edition)**。

如果单位管理的电脑没有「仍要运行」按钮，请联系管理员。若 Windows 安全中心明确报告检测到威胁，请停止安装。[微软 SmartScreen 说明](https://learn.microsoft.com/zh-cn/windows/apps/package-and-deploy/smartscreen-reputation)

## 核对下载文件

桌面两端可以使用同一发行版本的 `SHA256SUMS.txt` 核对下载文件。安卓版使用 [Android 发行页](https://github.com/bk2012023/feaulle-eqhub-fan-edition/releases/tag/android-v0.1.11)中的 `SHA256SUMS-Android.txt` 核对 APK。

在 macOS 终端运行 `shasum -a 256 文件名`，在 Windows PowerShell 运行 `Get-FileHash -Algorithm SHA256 "文件名"`。将结果与清单中同名文件的校验值比较。[1.0.10 校验清单](https://github.com/bk2012023/feaulle-eqhub-fan-edition/releases/download/v1.0.10/SHA256SUMS.txt)

## 为什么 Windows 版更大？

Mac 版直接使用系统自带的 SwiftUI 绘制界面、IOKit 与 USB 耳机通信、WebKit 显示登录页面。Windows 版随 Electron 分发 Chromium 和 Node.js，这些组件占了下载体积的大部分。安装程序使用 LZMA 整体压缩，可以离线安装。便携 ZIP 包含同一套程序，下载体积稍大。

## 登录和本机数据

可离线浏览内置目录，收藏和调音副本保存在本机。按提示登录绯乐账号后，可以同步个人配置。删除官网配置会影响账号中的原件，操作时请确认所选条目。

安装完成后可从预设库开始。[按步骤使用](workflows.md) · [完整窗口图解](panels.md) · [返回项目首页](../README.md)
