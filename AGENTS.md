# OpenDTX 开发约定

## 项目结构

- `Sources/OpenDTXCore/`：纯 Swift 的 DTX 数据模型、解析器与曲库扫描器；保持与 UI、Metal、AVFoundation 解耦。
- `Tests/OpenDTXCoreTests/`：核心解析器测试。
- `OpenDTXApp/`：iPad App、SwiftUI 界面、Metal renderer、音频播放及 Objective-C 解码桥接。
- `miniaudio/`：第三方 `miniaudio.h` 与 Vorbis 后端 `stb_vorbis.c`。不要改动第三方实现，除非是在升级该依赖。
- `DTXmaniaNX/`：行为和规则的参考项目，不能作为 OpenDTX 的编译依赖。
- `DTX_charts/`：本地调试谱面，已被 `.gitignore` 忽略。不得提交社区曲包、音频或生成缓存。

## 音频

- `AudioDecoder.m` 是唯一包含 `MINIAUDIO_IMPLEMENTATION` 的翻译单元；不要在其他文件再次定义它。
- OGG 先由 miniaudio/stb_vorbis 在内存中解码，再通过 `ExtAudioFile` 写为 Float32 PCM CAF。不要在游戏播放链路中再次将 OGG 转 AAC。
- 缓存只写入 `Caches/DTXAudio`，绝不能修改源谱面目录。
- `AudioPlayer` 是 `@MainActor`。耗时的文件读取、解码和 CAF 写入必须保持在脱离主线程的任务中。
- 修改缓存格式或解码策略时，更新 `AudioAssetResolver` 的缓存格式版本，避免复用不兼容的旧文件。

## 渲染与时序

- `MetalNoteView` 默认 60Hz，之后由设置项控制 60/120Hz；不要把 120Hz 固定为默认值。
- 音符时间在切换谱面时预计算。绘制帧只处理可见时间窗内的音符，禁止在 `draw(in:)` 中遍历整张谱面或调用 `DTXChart.seconds(at:)`。
- 复用 Metal 资源，避免在每一帧新建 `MTLBuffer`。播放画面中的 CPU/GPU 峰值会造成音频缓冲不足。
- 音频时钟以 `AVAudioPlayer.currentTime` 为准；渲染只读取它，不能反向驱动或阻塞音频播放。

## 曲库与资源

- 当前 `LibraryViewModel` 只加载打包的 `Introduction (Full)`，以方便调试。若扩展为完整曲库扫描，应加载 `DTX_charts` 根目录并保持“一个子目录是一首歌”的规则。
- 将新调试资源加入 target 前，确认 `OpenDTX.xcodeproj/project.pbxproj` 中的资源路径与文件系统一致。
- 通过 DTX 相对路径解析音频与封面；保留原始文件名，不要假定大小写或扩展名固定。

## 验证

- 修改解析器后运行：`swift test --disable-sandbox`
- 修改 App Swift/Objective-C/Metal 后，在 Xcode 对 iPad Simulator 构建并运行。
- 修改音频或渲染时，至少用包含密集音符的谱面连续播放，确认经过判定线时没有掉帧、爆音或音质变化。
- 变更 `Info.plist` 后确认存在 `CFBundleExecutable = $(EXECUTABLE_NAME)`，否则模拟器会拒绝安装应用。

## 代码风格

- 使用 Swift 6；核心模型尽量保持 `Sendable` 与值类型。
- 错误信息面向用户时使用中文；代码标识符与 API 名称使用英文。
- 仅修改与当前任务相关的文件；保留用户已有的未提交改动。
