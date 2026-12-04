# Feaulle EQHub (Fan Edition) for Windows

适用于绯乐设备的独立 Windows x64 客户端。预设目录、型号资料、产品图和游戏图标与同一项目的 Mac 版共用。

## 打开应用

完整解压 Windows x64 便携包，进入解压后的目录，双击 `Feaulle EQHub (Fan Edition).exe`。关闭主窗口后，点击通知区域的应用图标可重新打开。在图标的右键菜单中选择「退出」即可结束程序。登录时自启默认关闭，可在设置中开启。启用后请保留解压目录。若将便携版移至其他位置，可以在新目录启动后重新开启自启动。

## 使用

接上耳机并在右上角耳机菜单选择「跟随连接的耳机」。可以在预设库切换官方精调与社区作品、收藏预设、查看参数。在「我的调音」中创建或编辑本机配置。点「应用到耳机」后按提示登录并核对目标，成功状态以设备回执为准。幻 MAGIC 使用产品官网的解码器编辑器。

Windows 上首次使用账号功能时，在应用打开的绯乐官网登录。本机草稿、收藏、登录状态保存在当前 Windows 用户的数据目录。

## 从源码运行

使用 Node.js 24 和 npm。在保留同级 `Sources/PhantomStudio/Resources` 的项目中，进入 `windows` 并运行：

```powershell
npm ci
npm test
npm start
```

运行 `npm run package:win` 在项目的 `dist` 目录生成 x64 便携 ZIP。首次构建需从 Electron 的官方发布下载锁定版本的运行时。可用 `FEAULLE_ELECTRON_ZIP_DIR` 指定已下载官方压缩包的目录，脚本会核对 SHA-256。
