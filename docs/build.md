# 从源码构建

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
