# 下载和安装

在[项目发行页](https://github.com/bk2012023/feaulle-eqhub-fan-edition/releases/latest)选择你的系统。本页对应 v1.0.7。

| 系统 | 文件 | 安装方式 |
| --- | --- | --- |
| macOS 14 及以上，Apple Silicon | DMG | 打开磁盘映像，把应用拖进「应用程序」。 |
| Windows 10 / 11，x64 | Setup.exe | 先退出托盘中的旧版，运行安装程序，再从开始菜单打开。 |
| Windows 便携版，x64 | ZIP | 完整解压到固定目录，双击 `Feaulle EQHub (Fan Edition).exe`。 |

从旧版升级时，先退出正在运行的客户端。macOS 请打开新安装的 `Feaulle EQHub (Fan Edition).app`，确认调音和收藏后，可移走旧版应用。

首次打开默认为深色。「设置 → 外观」里可以切换浅色或跟随系统，升级会保留已保存的选择。

## 首次打开时，系统为什么可能提示无法验证发布者？

1.0.7 的 macOS 版尚未经过 Apple 公证，Windows 安装包尚未签名。请从[项目发行页](https://github.com/bk2012023/feaulle-eqhub-fan-edition/releases/latest)下载。核对文件时，选用与下载版本相同的 `SHA256SUMS.txt`。

在 macOS 终端运行 `shasum -a 256 文件名`，在 Windows PowerShell 运行 `Get-FileHash -Algorithm SHA256 "文件名"`。将结果与清单中同名文件的校验值比较。[1.0.7 校验清单](https://github.com/bk2012023/feaulle-eqhub-fan-edition/releases/download/v1.0.7/SHA256SUMS.txt)

## 为什么 Windows 版更大？

Mac 版直接使用系统自带的 SwiftUI 绘制界面、IOKit 与 USB 耳机通信、WebKit 显示登录页面。Windows 版随 Electron 分发 Chromium 和 Node.js，这些组件占了下载体积的大部分。安装程序使用 LZMA 整体压缩，可以离线安装。便携 ZIP 包含同一套程序，下载体积稍大。

## 登录和本机数据

可离线浏览内置目录，收藏和调音副本保存在本机。按提示登录绯乐账号后，可以同步个人配置。删除官网配置会影响账号中的原件，操作时请确认所选条目。

安装完成后可从预设库开始。[按步骤使用](workflows.md) · [完整窗口图解](panels.md) · [返回项目首页](../README.md)
