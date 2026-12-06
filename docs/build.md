# 从源码构建

## 双端共用一个 Git 仓库

首次在一台开发机上接手项目，可以用 GitHub Desktop 的 **File → Clone Repository → URL**，填入下方仓库地址，选择一个新的空目录。也可以在终端运行：

```sh
git clone https://github.com/bk2012023/feaulle-eqhub-fan-edition.git
cd feaulle-eqhub-fan-edition
```

已有克隆可以直接在 GitHub Desktop 用 **File → Add Local Repository** 打开仓库根目录。macOS 源码位于 `Sources/PhantomStudio/`，Windows 源码位于 `windows/`。两端共用 `Sources/PhantomStudio/Resources/` 中的型号、预设和图片。若 Windows 上还有以前手动复制的开发目录，请先保留原目录，在旁边克隆，再对照源码合入需要保留的改动。

日常开发时，先在干净的 `main` 上点 **Fetch origin**，有更新时点 **Pull origin**。为本次改动新建分支，提交并推送后，另一台电脑即可获取并切到同一分支继续工作。修改共用资源时，请在两端验证；准备合入 `main` 时可通过 Pull Request 审阅差异。

要查看某个发行版的源码，可在 GitHub 的 **Tags** 中选择对应版本，或在本地运行 `git show v1.0.7` 查看该标签。推送新的 `v*` 标签会触发双端测试、打包和 GitHub Release 发布。发布前请核对标签版本与 `script/Info.plist`、`windows/package.json` 一致，并在 `CHANGELOG.md` 记录该版本的变化。

## 在本机构建

**macOS** 需要完整 Xcode 26 或更新版本及其命令行工具。在仓库根目录运行以下命令。发行包架构取决于构建机器。

```sh
swift test
./script/build_and_run.sh --run
./script/package-macos.sh
```

**Windows** 使用 Node.js 24 和 npm。进入 windows 目录后运行以下命令。

```sh
npm ci
npm test
npm start
npm run package:win
python scripts/build-installer.py
```

最后一步需要 Python 3.9+ 和 PATH 中的 NSIS 3（makensis）。构建结果在仓库根目录的 dist/。提交不包含构建缓存或依赖目录。

[返回项目首页](../README.md)
