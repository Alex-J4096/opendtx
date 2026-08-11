# OpenDTX

OpenDTX 是一个面向 iPad 的 DTX 谱面播放器原型。目前覆盖 DTX 解析、调试曲包加载、主音频播放与 Metal 音符滚动渲染。

## 当前能力

- 解析 Shift-JIS 或 UTF-8 编码的 `.dtx` 文件。
- 支持 `bsc`、`adv`、`ext`、`mstr` 四个难度，并将同一目录下的难度文件归为一首歌。
- 显示基础的多轨音符下落画面；默认以 60Hz 刷新，后续可由设置项切换至 120Hz。
- 播放 `.ogg`、`.m4a`、`.mp3`、`.wav`、`.aif`、`.aiff` 或 `.caf` 主音频。
- 包含 DTX 解析器的 Swift Package 单元测试。

`DTXmaniaNX/` 是参考实现，仅用于研究后续逻辑；OpenDTX 不直接引用其项目代码。

## 运行

1. 用 Xcode 打开 [OpenDTX.xcodeproj](OpenDTX.xcodeproj)。
2. 选择 iPad Simulator 或已配置签名的 iPad。
3. 按 `⌘R`。

当前调试入口只会加载已加入 App target 资源的 `DTX_charts/Introduction (Full)`。该目录中的 `bsc.dtx`、`adv.dtx`、`ext.dtx`、`mstr.dtx` 是同一首歌的不同难度；`DTX_charts` 整体被 Git 忽略，不会提交社区谱面或调试资源。

若出现模拟器安装时报 `MissingBundleExecutable`，请在 Xcode 使用 **Product > Clean Build Folder**，删除旧的模拟器 App 后再次运行。

## OGG 音频链路

`AVAudioPlayer` 不能直接播放 OGG，因此首次播放 OGG 时会：

1. 将 OGG 文件映射并读入内存。
2. 通过 `miniaudio/miniaudio.h` 与 `miniaudio/stb_vorbis.c` 解码为交错 Float32 PCM。
3. 使用 iOS `ExtAudioFile` 写入无损 PCM `.caf`。
4. 由 `AVAudioPlayer` 在 `.playback` 音频会话中播放该 CAF。

生成的 CAF 位于 `Caches/DTXAudio`，缓存键包含源路径、大小、修改时间与缓存格式版本。缓存不会修改原始谱面，系统也可自行清理它。采用 PCM 而非再次编码 AAC，可避免二次有损压缩，并降低游戏过程中的音频解码压力。

## 开发与验证

解析器测试：

```sh
swift test --disable-sandbox
```

如需在命令行构建 App，可在安装完整 Xcode 组件后执行：

```sh
xcodebuild -project OpenDTX.xcodeproj -scheme OpenDTX \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator'
```

详见 [AGENTS.md](AGENTS.md) 中的目录职责、音频和渲染约束。
