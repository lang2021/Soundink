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

## 自适应空闲预算 · V0.18.4

产品目标是常态内存较低、约 500 MB，允许录音和重文档产生临时峰值。这是工作集软目标，不是进程级的分配硬上限。

Recorder 在安排空闲释放时采样自身物理内存账本。超过 250,000,000 字节时，保留时间最多 5 秒；低于阈值时沿用配置的最大时间，通常为 60 秒。macOS 内存压力警告或严重通知会请求在空闲时立即释放，恢复正常的通知会清除压力状态。录音、暂停和正在转录的会话保持保护。模型释放后，通过 malloc_zone_pressure_relief 将分配器未使用页面交还系统。此阈值仅覆盖主进程，为 WebKit 留出空间。

ManuscriptHost 在短笔记间继续复用编辑器。切换离开的文档如果包含至少 600 个换行、超过 128 KiB 源码或 Mermaid 围栏，就重新创建正文 WKWebView，在文档切换边界丢弃旧文档的引擎、解析 DOM 和历史。原有切换前保存逻辑仍负责保存，输入期间不会重建当前文档。代价是这些切换需要重新加载 WebKit，视图代次检查拒绝过时回调。

FinishTests.testIdleBudgetAdaptsWithoutExtendingConfiguredDelay 验证保留策略，生命周期测试验证暂停和空闲期间的压力处理。ReadingTests.testReclaimPolicyKeepsShortNotesAndRecognizesHeavyContent 覆盖源码策略。相对图片切换测试增加了短笔记复用、长文回收、图片正确性和原文件不变的检查。

真实模型隔离实验中，安排自适应释放并等待 7 秒后，测试宿主从 1,775.53 MiB 降至 178.59 MiB，回收约 1,597 MiB。该实验不含 WebKit。

另一组相同界面操作依次打开短文、900 块长文、返回短文，再进行五轮图表与短文切换，最后等待 18 秒。关闭宿主回收时，新增 WebKit/GPU 进程 RSS 为 504.8 MiB，测试主进程 RSS 为 97.5 MiB，总计约 632 MB。启用回收后分别为 288.7 和 102.8 MiB，总计约 411 MB。每种配置只运行一次，使用合成笔记并关闭模型。RSS 求和可能重复计入共享页面，不能据此保证任意文档都符合预算。正在显示的大文档、图片和录音仍可能超出目标。

共享 WebKit 临时数据存储的实验未显著降低进程数量或内存，已撤回。探针与证据保留在 .build/budget 和 .build/budget-*.log。此次未重新测量硬件字幕延迟，模型、识别器和采集路径沿用 V0.18.3。高模型占用会将热复用窗口缩短到五秒，稍后开始的新录音会承担已记录的冷启动开销。

## 原生稿件顶部工具 · V0.18.5

正式 DocumentTools 工具行直接使用已有 SwiftUI 控件，保持 144 × 28 的位置与尺寸，以及保存状态、窗口置顶、搜索、Markdown 源码和导出操作。图标采用系统符号，搜索和源码保留选中背景，保存提示支持中英文，并保留现有快速提示浮层。该版本保留了独立网页组件，V0.18.8 将剩余测试迁到生产组件后移除了这条路径。

隔离测试使用匹配源码和已安装页面资源，复现 V0.18.4 的五轮长文、图表切换与暂停 7 秒的录音。新增 WebKit/GPU PID 数从五个降为四个。普通阅读的主进程及新增 WebKit/GPU RSS 合计约 343.6 MB，切换后约 361.8 MB；前一次 V0.18.4 样本分别为 396.7 和 411.5 MB。录音结束空闲 30 秒的新样本约 436.6 MB，前次为 427.8 MB。每种配置只有单次采样，RSS 还涉及共享页面，不能声称录音后占用得到改善。已经验证的收益是日常阅读占用降低，并减少一个网页进程。音频帧数和转录文字检查通过。

ReadingTests.testNativeNoteToolsHaveNoWebKitAndKeepFiveHints 验证正式工具行不创建 WebView，并保留五个悬停提示目标。独立的可见 NSApplication 探针向四个按钮发送鼠标按下和松开事件，确认置顶状态和搜索、源码、导出回调。在隐藏 XCTest 环境中，无障碍树和鼠标事件未触发操作，可见探针通过记录在 .build/native-tools-check-run.log。实验和内存日志保留于 .build/native-tools 与 .build/native-tools-memory.log。冷启动录音继续沿用 V0.18.4 的模型和识别器路径。

## 录音结束后的分配器残留 · V0.18.6

PERF-01 的后续调查识别出模型上下文释放之后的另一层内存保留。在带自动释放池的独立加载、释放进程中，物理占用仍为 175.9 MiB。vmmap 将约 142 MiB 归为 MALLOC_LARGE (empty)，heap 显示仍存活的分配仅约 12.8 MB。重复调用 malloc_zone_pressure_relief 均返回零，占用保持原值。单独启用 aggressive madvise 的结果相同。

在进程启动前配置 MallocLargeCache=0 后，释放后的占用降至 17.7 MiB。Apple 分配器在初始化时读取此开关，用它控制大块分配缓存。应用包现通过 Info.plist 的 LSEnvironment 提供该值，覆盖平时通过 Finder 和 open 打开的方式。使用独立标识、已签名的实验应用，通过 open 启动，释放后为 18.3 MiB。配置仅作用于本应用进程。直接调用 CLI 可在环境中提供 MallocLargeCache=0 后测量。[Apple 分配器实现](https://github.com/apple-oss-distributions/libmalloc/blob/main/src/malloc.c) [Apple 大块分配缓存](https://github.com/apple-oss-distributions/libmalloc/blob/main/src/magazine_large.c)

WhisperModel 在初始化、每次同步解码及销毁处设置 autoreleasepool。独立对照显示，这个生命周期边界可减少原残留中的约 11 MiB。模型选择、解码选项、暂停时的会话保留和自适应空闲计时继续沿用现有行为。缓存配置以减少大块分配复用为代价，降低日常工作集。字幕延迟的检查结果列于下文。

先前的模型释放测试通过弱引用验证对象销毁，会漏掉销毁后被分配器保留的页面。FinishTests.testReleasedModelReturnsLargeAllocations 新增三轮完整加载、空闲释放，检查相对测试宿主初始基线的物理占用增量低于 64 MiB。本地门禁在进程启动前设置与应用包相同的分配器环境。DeploymentTests.test_launch_services_returns_freed_large_allocations 验证打包声明。内存检查要求隔离目录与该分配器环境，直接执行 swift test 缺少这些条件时会跳过这一项物理内存检查。

可重复的诊断材料位于开发工作树的 .build/residual，包括独立实验源码与启动器、vmmap/heap 分类、单变量对照，以及使用合成笔记和音频的 WebKit 与录音组合测试。已有 PERF-01 索引指向本双语记录，本次补充分配层面的证据和回归覆盖。

### 组合验收

组合测试使用对应的生产源码与已安装 V0.18.5 的 HTML/JavaScript 资源，本补丁未改动这些资源。打开 900 个块的合成长文，循环五轮长文、Mermaid、短文切换。随后将中英混合 WAV 实时回放到生产的 AudioCapture、LiveTranscriber 和 Recorder，暂停 7 秒、继续、结束，并在空闲 7、15、30 秒取样。空闲后再次录音，重复暂停、继续、结束，再等 7 秒取样。硬件麦克风输入由可控 RecordingInput 替代。检查稿件内容、防幻觉与保存 WAV 的精确帧数。

一轮当前源码的对照开启大块缓存，最终优化轮在进程启动前关闭缓存。两轮均包含自动释放池。空闲 30 秒，对照组主进程物理占用为 225.66 MiB，优化组为 43.03 MiB。宿主与新出现的四个 WebKit/GPU 进程的物理占用计数合计，分别为 376.5 MB 和 184.4 MB。这些计数包含系统的物理内存记账，已排除原本存在的其他 WebKit PID。物理占用与常驻页面合计分别记录。

同一对照的总 RSS 为 452.9 MB，优化轮为 265.0 MB，第二次录音后为 286.4 MB。较早一轮通过的优化测试，30 秒总 RSS 为 408.2 MB，主进程物理占用为 39.33 MiB。各轮 RSS 会受干净页常驻状态与内存压力影响。可重复的主进程物理占用下降，以及当前对照、优化的物理占用计数，确认了这部分分配回收。之前 V0.18.5 的 436.6 MB 仍保留为历史 RSS 数据。

最终优化轮第二次录音后的空闲主进程物理占用为 43.05 MiB，与第一次 30 秒取样相差 0.02 MiB 以内。首条字幕和模型加载时间列于下文。测试采用合成音频实时回放，计时包含模型准备，目标选择和硬件授权在计时范围外。沿用现有本地模型，录音时总 RSS 临时峰值仍约 2.1 GB。

| 回放 | 模型准备 | 从请求模型至首条字幕 |
| --- | --- | --- |
| 开启大块缓存的对照 | 0.718 秒 | 3.125 秒 |
| 最终优化轮，第一次录音 | 0.548 秒 | 2.954 秒 |
| 最终优化轮，空闲释放后的第二次录音 | 0.397 秒 | 2.815 秒 |

这些是相同 WAV 的单次观测。优化轮两次录音均通过稿件和帧数检查。较早一轮优化的首条字幕为 2.992 秒。本地验收入口为 swift test --filter CombinedMemoryProbe，提供合成样本并在启动前设置 MallocLargeCache。测试源码、解析器、control.log、treatment.log、treatment.err 与 JSON 指标保存在 .build/residual。执行后移除 Tests 中的临时测试。永久门禁继续覆盖模型释放、转录稿、暂停续录与应用包检查。

## 前端退役路径 · V0.18.8

DocumentTools 使用原生 SwiftUI 工具行，移除了已退役的 DocumentToolsWeb 桥接、React 页面、消息分支及其专用图标导出。ButtonHintsAcrossNativeAndWebControls 现在验证生产中的 TypographyWeb 格式栏。ReadingTests.testNativeNoteToolsRenderStatusAndAvailability 覆盖保存提示、窗口置顶标签和禁用操作，已有的无 WebKit、五个提示目标测试覆盖原生工具行。DiaryView 在执行文档操作前继续核对当前选中的文档。

上文历史探针与实测对应各自记录的版本，复跑旧探针时使用对应标签。Tests/quality_plan_test.py 检查退役的根目录网页入口及当前前端包归属，Sidebar 构建启用 TypeScript 未使用局部声明和参数检查。
