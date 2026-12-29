# 录音模型生命周期 · V0.18.3

[英文正式版](Model-Lifecycle.en.md)

## 功能地图

打开应用或笔记时不加载 Whisper。开始录音时，Recorder.startLive 先尝试用户选择的 Apple Speech 引擎。选择 Whisper 或需要回退时才加载 Whisper。并发请求共用同一个初始化任务。识别会话准备完成后才开始麦克风采集，因此冷启动包含模型准备时间。

暂停保留输入和识别会话，包括模型。继续录音复用原会话，暂停后切换笔记仍然保留。录音、暂停、请求准备和转录期间不会因空闲计时而释放。确认退出时先结束录音，再等待模型清理。

录音完成、可恢复的启动或采集错误、手动处理任务结束后，安排空闲 60 秒释放模型。期间再次录音会取消计时并复用模型。只使用 Apple Speech 不启动 Whisper。回退到外部重新转录时可能提前清掉缓存模型，尚未结束的实时会话会保持自己的引用直到完成。

Recorder.recordingModel 和 scheduleModelRelease 管理初始化和空闲计时，测试可以注入时长。删除了 SwiftUI、WebKit 和 JavaScript 中的首屏预热信号。hasRecordingModel 表示正在加载或已持有模型。通过代次检查，避免旧初始化任务失败时清掉后来的新请求。

## 验证

FinishTests.testModelLoadsOnDemandAndReleasesAfterIdle 验证普通启动、模型身份共享、暂停保护、空闲到期、再次启动取消释放及显式退出。FinishTests.testBrowseWhilePausedAndQuitFromDifferentDiary 用受控会话覆盖录音器的实际状态切换。ReplayTests.testLiveMixedLanguageAndPause 使用本地识别器和中英文合成音频验证两次暂停。相关本地门禁覆盖录音、转录、界面、存储和 CLI。

30_Workbench/soundink-memory-audit 的调查确认约 1,597 MiB 模型分配可释放。之前推迟到首屏后预热改善了首屏速度，仍保留空闲模型常驻。此次生命周期移除了这一触发点。当前版本的内存和首条字幕测量结果见下文。真实麦克风权限和采集启动延迟需要另行人工验收。

## 实测 · 2026-12-29

隔离测试使用真实模型和默认 60 秒保留时间。同一测试宿主先执行了合成录音测试，空闲物理账本为 206.81 MiB，加载后 1,808.83 MiB，安排空闲释放并等待 62 秒后降至 211.55 MiB，回收约 1,597.28 MiB。该数据属于测试宿主，不含 WebKit 和真实麦克风采集。

同一份中英文合成 WAV，单次冷启动加载模型耗时 0.575 秒，从模型请求到首条字幕 2.794 秒；单次已加载对照中，模型复用少于 0.001 秒，首条字幕 2.163 秒。两组均产生 12 次更新，通过文本和幻觉检查，并完成两次暂停与恢复。这反映了冷启动取舍，不能作为统计延迟保证。音频按实时速度回放，计时不含目标笔记选择、麦克风授权和硬件输入启动。

临时 MemoryProbe、LifecycleReplayProbe 源码和日志保留在本地 .build/model-lifecycle。正式门禁使用永久生命周期测试及中英文回放测试。此次选定默认空闲保留 60 秒，方便连续录音，后续可在代码中调整。
