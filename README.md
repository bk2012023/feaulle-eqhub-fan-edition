<h1 align="center">Feaulle EQHub (Fan Edition)</h1>

<p align="center"><strong>在 Android、macOS 和 Windows 上给绯乐耳机调 EQ</strong></p>

<p align="center"><a href="https://github.com/bk2012023/feaulle-eqhub-fan-edition/releases/download/android-v0.1.11/Feaulle-EQHub-FE-0.1.11-Android.apk"><strong>下载 Android 内测版</strong></a> · <a href="https://github.com/bk2012023/feaulle-eqhub-fan-edition/releases/download/v1.0.9/Feaulle-EQHub-Fan-Edition-1.0.9-macOS-arm64.dmg"><strong>下载 macOS 版</strong></a> · <a href="https://github.com/bk2012023/feaulle-eqhub-fan-edition/releases/download/v1.0.9/Feaulle-EQHub-Fan-Edition-1.0.9-Windows-x64-Setup.exe"><strong>下载 Windows 版</strong></a> · <a href="https://github.com/bk2012023/feaulle-eqhub-fan-edition/releases/tag/v1.0.9">桌面版 v1.0.9</a> · <a href="https://github.com/bk2012023/feaulle-eqhub-fan-edition/blob/main/LICENSE">MIT 许可</a></p>

## Android 版 · 0.1.11 内测

[![手机竖屏调整频段增益，平板横屏并排显示预设库与均衡曲线](docs/media/android-phone-tablet.png)](docs/android.md)

在手机或平板上按名称、作者或标签搜索，当前耳机型号的官方预设和社区作品会出现在同一份结果里。打开喜欢的 EQ，点「编辑副本」上下拖动频段推子，上方的曲线会跟着变。

接上影 Phantom、虹 Rainbow 或涟 LIAN III，选一套已保存的免费预设，点「应用到耳机」即可通过 USB 离线写入。需要 USB 授权时按手机提示操作，写入进度显示在按钮上，最后弹出回执结果。首次安装默认黑白配色、浅色模式。

[Android 下载与使用指南](docs/android.md) · [下载 APK 和校验文件](https://github.com/bk2012023/feaulle-eqhub-fan-edition/releases/tag/android-v0.1.11) · [查看宣传长图](docs/media/eqhub-android-0.1.11.png)

<details>
<summary>展开安卓版宣传长图</summary>
<p align="center"><a href="docs/media/eqhub-android-0.1.11.png"><img width="600" src="docs/media/eqhub-android-0.1.11.png" alt="Feaulle EQHub FE 安卓版的官方与社区预设搜索、频段推子和离线 USB 写入说明"></a></p>
</details>

## 为什么做这个工具

找到一套喜欢的预设，有时只想再改一点低频。用 **Feaulle EQHub (Fan Edition)**，可以把原作留在预设库，另存一份自己的调音。接上耳机后，原作和副本都可以选来写入。[绯乐官网](https://www.feaulle.com/) · [官方 EQ 网页](https://eqhub.feaulle.com/)

## 桌面版核心特性

<p align="center"><img src="docs/media/overview.jpg" alt="Feaulle EQHub (Fan Edition) — 在 macOS 和 Windows 上选预设、调 EQ，把设置写入耳机。" width="100%"></p>

Feaulle EQHub (Fan Edition) 基于绯乐官方的「声境」调音服务开发。你可以在 macOS 或 Windows 上浏览官方精调和社区预设，登录绯乐账号后同步个人配置，也可以把喜欢的预设另存一份，在本机微调。应用到耳机时，客户端通过官方接口获取写入指令，再通过 USB HID 将 EQ 写入支持的耳机，并根据耳机返回的回执确认结果。

- **预设与收藏**　按设备浏览官方精调和社区作品，按名称、作者或标签搜索。点卡片上的星标收藏，下次用「只看收藏」找回。
- **曲线与参数**　查看均衡曲线、各频段设置和作者说明。在曲线上移动指针，可读取对应频率的数值。
- **本地微调**　从预设复制一份，或在「我的调音」新建平直 EQ。逐段调整滤波器类型、频率、增益和 Q 值，也可以调整整套 EQ 的增益。曲线随参数更新。有型号频响数据时，还能对照原始频响与调音后的预计频响。
- **官网同步**　更新设备清单和当前型号的预设。登录绯乐账号后，还能把官网保存的个人配置取回到「我的调音」。
- **写入耳机**　通过 USB 把选好的 EQ 写入匹配的耳机，写入状态显示在列表标题旁。

## 桌面版支持设备

| 型号 | 预设浏览与参数查看 | 本地微调 | 写入方式 |
| --- | :---: | :---: | --- |
| **影 Phantom** | 支持 | 支持（新建 6 段） | 客户端 USB 写入，校验设备回执 |
| **虹 Rainbow** | 支持 | 支持（新建 8 段） | 客户端 USB 写入，校验设备回执 |
| **涟 LIAN III** | 支持 | 支持（新建 6 段） | 客户端 USB 写入，校验设备回执 |
| **幻 MAGIC · 解码器** | 支持 | — | 点「前往官网调音」，在[官方解码器编辑器](https://eqhub.feaulle.com/eq/decoder)连接设备并写入 |

表中段数指新建调音。微调已有预设会沿用原作的频段。参数详情以作品公开或账号获准读取的内容为准。

## 桌面版界面与操作

### 在预设库选一套 EQ

[![macOS 预设库完整窗口。标注指向设备菜单、选中的「流行女声」卡片和「曲线与参数」。](docs/media/select-guide.jpg)](docs/media/library.jpg)

点右上角的耳机图标选择型号，或选「跟随连接的耳机」。在「官方精调」或「社区作品」中点一张卡片，窗口上方会显示选中的作品。想直接用原作，可以接着点「应用到耳机」。

### 查看曲线和频段参数

[![macOS「曲线与参数」窗口。左侧是所选 EQ 的均衡曲线，右侧是各频段的类型、频率、增益和 Q 值。](docs/media/detail-guide.jpg)](docs/media/detail.jpg)

选好 EQ 后点「曲线与参数」。图中打开的是已保存的「流行女声 · 演示副本」，在右侧能读到第一段的设置为 30 Hz、−2.4 dB、Q 0.5。点「完成」回到主窗口。

### 微调并保存副本

[![macOS 自定义 EQ 编辑器。标注指向频段控件和右下角的「保存调音」。](docs/media/edit-guide.jpg)](docs/media/editor.jpg)

回到「预设库」，选中原作并点「微调副本」。图中把第一段 30 Hz 的增益从 −2.5 dB 调到 −2.4 dB，其余频段保持原值。点「保存调音」，会进入「我的调音」并选中刚保存的副本。以后要接着改，点「编辑调音」。

### 把选好的 EQ 写进耳机

[![macOS「我的调音」窗口。标注指向「应用到耳机」和列表标题旁的状态，截图时耳机尚未连接。](docs/media/apply-guide.jpg)](docs/media/apply.jpg)

联网，通过 USB 只接一台与所选 EQ 型号匹配的耳机。点「应用到耳机」，按提示登录绯乐账号，核对型号和 EQ 名称，再点「确认应用」。列表标题旁出现绿点和 EQ 名称，表示耳机已确认本次写入。

## 桌面版快速开始

1. **安装客户端。** macOS 14 及以上的 Apple Silicon 电脑使用 DMG，打开后将应用拖入「应用程序」。Windows 10 / 11 x64 可运行安装程序，或把[便携版 ZIP](https://github.com/bk2012023/feaulle-eqhub-fan-edition/releases/download/v1.0.9/Feaulle-EQHub-Fan-Edition-1.0.9-windows-x64.zip)完整解压后运行。
2. **选预设。** 初次打开默认为深色。在右上角选型号，到「预设库」点选作品。想看参数时点「曲线与参数」，想改一份时点「微调副本」。
3. **试听。** 耳机用户接好 USB 后点「应用到耳机」并确认，看到本次写入的绿点后播放熟悉的音乐。幻 MAGIC 用户在客户端选好作品后，点「前往官网调音」。

<details>
<summary><strong>常见问题 · 下载与安装、耳机连接与外观</strong></summary>

**在哪里看版本号？** 点顶部「软件说明」，或打开右上角的「设置」。标题下方会显示当前安装的版本。

**macOS 提示「Apple 无法验证」，怎么打开？** 确认应用来自本项目发行页后，点「完成」。打开「系统设置 → 隐私与安全性」，向下找到 Feaulle EQHub (Fan Edition)，点「仍要打开」，再按提示确认。[Apple 操作说明](https://support.apple.com/zh-cn/102445)

**Windows 下载或打开安装包时出现提示，怎么继续？** 确认安装包来自本项目发行页后，按看到的提示操作。

- **Edge 下载时提示「通常不会下载」**　打开该下载项的「更多操作」（…），点「保留」。在确认窗口展开「删除」旁的小箭头，选「仍然保留」。[Edge 下载说明](https://learn.microsoft.com/zh-cn/deployedge/microsoft-edge-security-smartscreen)
- **双击安装包后提示「Windows 已保护你的电脑」**　点「更多信息」，核对安装包文件名，再点「仍要运行」进入安装向导。如果已经看到安装向导，按向导继续即可。[Windows SmartScreen 说明](https://learn.microsoft.com/zh-cn/windows/apps/package-and-deploy/smartscreen-reputation)

**客户端显示「等待耳机连接」，如何重新检测？** 只保留一台可调音的 USB 耳机，选择「跟随连接的耳机」。在设置中点「重新检测」（macOS）或「检测设备」（Windows）。

**看到「结果待确认」怎么办？** 这次写入还没有得到可校验的回执。先核对连接和当前音色，再决定是否重试。灰点旁的旧名称可能来自本机上次保存的写入记录。

**可以调整外观和自启动吗？** 在设置中可选深色、浅色或跟随系统，也可开启「登录时自动启动」。

**为什么两端的安装包大小差很多？** macOS 版直接使用系统自带的 SwiftUI 和 WebKit。Windows 版随 Electron 一起分发 Chromium 和 Node.js，这部分占了安装包的大头。需要核对下载文件时，可使用这版的 [SHA-256 校验清单](https://github.com/bk2012023/feaulle-eqhub-fan-edition/releases/download/v1.0.9/SHA256SUMS.txt)。

</details>

## 桌面版账号与数据说明

- **保存在本机。** 每个型号保留最近一次同步的目录和已取得的公开参数。「设置 → 官网同步」可查看最近同步时间。断网后仍可浏览这些预设、查看曲线、微调并保存副本。收藏和调音副本保存在当前电脑。「保存调音」存下的是本机副本，官网账号中的原作独立保留。
- **同步官网配置。** 在设置中登录绯乐账号，再点「立即同步」。自动同步可选每小时、每 6 小时或每天，在客户端运行期间生效，也可关闭。要从账号删除一份官网配置，选中那份配置后点「删除官网配置」，再确认「从官网删除」。
- **写入时需要联网。** 应用已有参数时无需等待整库同步。每次 USB 写入仍需连接绯乐服务，确认当前耳机、取得写入指令并校验本次回执。写入本机副本时，会将这份调音的频段和整体增益发送给官方服务。

## 免责声明

本项目由 [bk2012023](https://github.com/bk2012023) 独立维护，是社区开发的非官方客户端。原创代码和文档采用 MIT 许可。绯乐品牌、产品摄影和预设作品归各自权利人所有。[素材署名](https://github.com/bk2012023/feaulle-eqhub-fan-edition/blob/main/THIRD_PARTY_NOTICES.md) · [反馈问题](https://github.com/bk2012023/feaulle-eqhub-fan-edition/issues)

## 支持维护者

如果这个工具帮你调出了喜欢的声音，可以用微信请 **bk2012023** 喝杯咖啡。软件免费，赞赏随意。

<a href="docs/media/wechat-appreciation.jpg"><img src="docs/media/wechat.png" width="168" height="168" alt="bk2012023 的微信赞赏码"></a>
