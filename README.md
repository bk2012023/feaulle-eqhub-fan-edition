# Feaulle EQ Inform

适用于绯乐 USB DSP 耳机的独立桌面调音客户端。你可以对照曲线挑选预设，保存自己的副本，再将选定的 EQ 应用到连接的耳机。macOS 使用原生 SwiftUI 界面，Windows 使用 Electron。

[下载安装包](https://github.com/bk2012023/feaulle-eq-inform/releases/latest) · [项目介绍 HTML](docs/index.html) · [使用和构建](#从源码构建) · [更新记录](CHANGELOG.md)

![Mac 客户端预设库，列表标题右侧显示设备当前 EQ](docs/media/library.jpg)

## 安装

| 系统 | 下载文件 | 打开方式 |
| --- | --- | --- |
| macOS 14 或更高，Apple Silicon | macOS-arm64.dmg | 打开磁盘映像，将应用拖入 Applications，再从应用程序打开。 |
| Windows 10/11 x64 | Windows-x64-Setup.exe | 退出托盘中的旧版，双击安装程序，安装到当前用户目录。从开始菜单启动，可在系统的「已安装的应用」卸载。 |
| Windows x64 便携运行 | windows-x64.zip | 完整解压至固定目录，双击 Feaulle EQ Inform.exe。 |

两端首次启动都使用深色界面。可在「设置」的「外观」中选择浅色或跟随系统，升级会保留已保存的选择。

### 为什么 Windows 安装包比 Mac 大？

以 1.0.5 为例，macOS 的 DMG 约 6–7 MiB，Windows x64 的 Setup.exe 约 109 MiB。Mac 版直接使用系统自带的 SwiftUI 绘制界面、IOKit 与 USB 耳机通信、WebKit 显示登录页面，因此只需分发客户端和资源。Windows 版随 Electron 一起分发 Chromium 和 Node.js，这些运行组件占了下载体积的大部分。

Windows 安装程序使用 LZMA 整体压缩，可以离线安装。便携 ZIP 含有同一套程序，压缩方式不同，下载体积也更大。两种 Windows 包任选其一即可。

本版 macOS 应用使用本地签名，尚未进行 Apple 公证。Windows 安装包未做 Authenticode 签名。发布页提供 SHA-256 校验文件。项目介绍 HTML 可以从同一发布页下载，双击后可离线查看。

## 第一次使用

1. 接上兼容的 USB 耳机，在右上角耳机菜单选择「跟随连接的耳机」，或手动选一个型号浏览。
2. 在「预设库」选择官方精调或社区作品。点击卡片预览，打开「曲线与参数」可查看各频段。
3. 点击「微调副本」修改频率、增益、Q 值和作者说明。保存后可在「我的调音」找到这个版本。
4. 点击「应用到耳机」，按照提示在绯乐官方页面登录并确认目标。耳机回执确认后，列表标题旁会显示绿点和已应用的名称。灰色名称可表示上次写入记录，悬停可看详情。浏览另一张卡片不会自动写入设备。

影 Phantom、虹 Rainbow、涟 LIAN III 可在支持的设备上浏览并编辑耳机 EQ。幻 MAGIC 可在客户端预览，写入请使用官网解码器编辑器。实际可写性取决于型号匹配、USB 接口和设备回执。

## 数据与账号

客户端随包附有可离线浏览的公开目录。官网同步会访问绯乐的目录和设备服务。登录后可同步个人配置；本机草稿、收藏、登录会话和设备写入记录保存在当前系统用户的数据目录。删除官网配置会影响账号中的原件，操作前会要求确认。

## 从源码构建

**macOS** 需要完整 Xcode 26 或更新版本及其命令行工具。在仓库根目录运行以下命令。发行包架构取决于构建机器。

```sh
swift test
./script/build_and_run.sh --run
./script/package-macos.sh
```

**Windows** 使用 Node.js 24、npm，在 windows 目录运行：

```sh
npm ci
npm test
npm start
npm run package:win
python scripts/build-installer.py
```

最后一步需要 Python 3.9+ 和 PATH 中的 NSIS 3（makensis）。构建结果在仓库根目录的 dist/。提交不包含构建缓存或依赖目录。

## 参与项目

欢迎通过 [Issues](https://github.com/bk2012023/feaulle-eq-inform/issues) 提交问题和建议。反馈设备问题时，请附客户端版本、操作系统、耳机型号，以及触发问题的步骤。请勿附登录凭据或个人配置内容。提交修改前请运行对应平台的测试。

原创代码和原创文档采用 [MIT 许可证](LICENSE)。产品照片、商标、游戏图标和预设作品另有归属，详见[第三方内容说明](THIRD_PARTY_NOTICES.md)。本项目由社区独立维护。
