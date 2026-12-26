# V0.7 · Scratch 界面组件与功能复用清单

[返回融合计划](../Scratch-界面与功能融合清单.md) · [验证记录](验证记录.md) · [Scratch 原始功能清单](../../../docs/Scratch-功能与交互清单.md)

**V0.7.3 修订**　[设置页与字号](../V0.7.3/README.md)。U10 在格式栏仅保留字号，U11 调宽控件已停用。以下保留原验收记录。

**先接一块侧栏，优先使用原组件。** 最值得拿来的是能接收数据和点击回调的 ListItem、IconButton 与 Input。整块 Sidebar 还负责文件夹、拖放和笔记服务，把它一起搬进来会引入第二套文件管理。第一轮保留 Swift 管理的录音、选中日记、草稿和持久化。

对标为 Scratch 1.0.1（9a0cf13），起点为 SoundCanvas V0.6.0（d08b971）。**原用**指保留组件实现，在离线 WebKit 页面传入数据。**适配**指需要改接口、依赖或行为。**沿用**指已有原生实现继续负责，对照上游补缺。**暂缓**给出重评条件。☑ 为本轮已验收，◐ 为部分实施或仍有场景待验，☐ 为未开展。[V0.7.2 排版与格式栏](../V0.7.2/README.md) · [V0.7.1 实装证据](../V0.7.1/README.md) 与 [R-00 隔离验证](验证记录.md) 分开记录。

## 一、UI 组件

| 编号 | Scratch 源码 | 本地对应 | 决定与最小改动 | 验收 |
| --- | --- | --- | --- | --- |
| ◐ U01 | [App.css](../../../scratch/src/App.css)、[ThemeContext](../../../scratch/src/context/ThemeContext.tsx) | [Ink、PaperTheme](../../Sources/SoundCanvas/LibrarySidebar.swift) | 适配。Web 复用原配色变量和 Tailwind 样式，由 Swift 同步实际深浅色。原生沿用 Ink | 白纸、暖灰侧栏、正文、次文字与暗色配对核对。重启与系统切换时历史窗口同步 |
| ◐ U02 | [Button](../../../scratch/src/components/ui/Button.tsx)、[IconButton](../../../scratch/src/components/ui/index.tsx) | ToolButton、新建录音 | 原用。传入中文标题、禁用状态与一次点击回调。加号只发起录音 | 小号热区按 28 CSS px 核对，连点保护，拒绝授权不留空稿，悬停有说明 |
| ◐ U03 | [ToolbarButton](../../../scratch/src/components/ui/index.tsx)、[Tooltip](../../../scratch/src/components/ui/Tooltip.tsx) | [顶栏](../../Sources/SoundCanvas/DiaryView.swift) | 原用按钮和提示提供器。需选中态时才用 ToolbarButton，键盘可达性由容器补齐 | 选中、悬停、禁用、键盘焦点可区分。中文可访问名称与动作一致 |
| ☑ U04 | [PinIcon 等 SVG](../../../scratch/src/components/icons/index.tsx) | SF Symbols | 原用所需图标，Web 中按名称导入。原生工具仍用系统符号 | 同一排图标线宽、尺寸一致，两种主题均清晰，图钉不遮标题 |
| ☑ U05 | [ListItem](../../../scratch/src/components/ui/index.tsx) | [LibraryRow](../../Sources/SoundCanvas/LibrarySidebar.swift)、[JournalPreview](../../Sources/SoundCanvas/JournalPage.swift) | 原用。title 接展示标题，meta 接 shortTime，subtitle 接摘要，isSelected 和 isPinned 按 ID 映射。活动录音在外层保留专用状态 | 同名两篇选对 ID。空摘要、超长标题、置顶、正在录音和失败状态均能辨识 |
| ☑ U06 | [Input](../../../scratch/src/components/ui/Input.tsx) | [QueryField](../../Sources/SoundCanvas/PageSearch.swift) | 原用输入框，适配外层事件。全库搜索仍调用 LibrarySearch，组字期间不接管回车、方向键或 Esc | 中文选词不切篇，搜索三项可进第三篇，Esc 先清空再退出 |
| ☑ U07 | [Sidebar](../../../scratch/src/components/layout/Sidebar.tsx)、[NoteList](../../../scratch/src/components/notes/NoteList.tsx) | LibrarySidebar | 适配。用上述小组件组合单一侧栏视图，沿用分组与右键交互。去掉 NotesContext、文件夹树、拖放与 Git 页脚 | 百篇列表滚动时焦点可见，右键针对目标行，未保存时可正常切篇，录音时禁止切换 |
| ◐ U08 | [SidebarResizeHandle](../../../scratch/src/components/layout/SidebarResizeHandle.tsx)、[sidebar.ts](../../../scratch/src/lib/sidebar.ts) | SidebarSplit、DiaryView | 沿用原生分隔线及窗口约束，复用默认宽度 256 的设定。Scratch 范围 180–800 px，当前 194–460 pt 且需为正文留宽 | 拖动、双击复位、收栏、重启均恢复正确。760×550 时暂停和结束仍可见 |
| ◐ U09 | [SearchToolbar](../../../scratch/src/components/editor/SearchToolbar.tsx) | FindBar、PageSearch、QueryField | 适配。可复用展开、计数、前后和替换控件。先保留原生篇内条，若进入 Web 再加中文文案、组字拦截、只读限制和焦点恢复 | 三处高亮，双向跳转，组字回车不跳，原稿不能替换，全部替换一次撤销 |
| ☑ U10 | [Select](../../../scratch/src/components/ui/Select.tsx)、[EditorSettingsSection](../../../scratch/src/components/settings/EditorSettingsSection.tsx)、[editorFonts](../../../scratch/src/lib/editorFonts.ts) | [ManuscriptView](../../Sources/SoundCanvas/ManuscriptView.swift)，左下角 Aa 展开设置 | 原用 Select，适配排版样例和选项。字体枚举留在 macOS，跳过 Tauri 字体调用。默认 16 pt、行高 1.6、字重 600 | EDIT-05。中英标点可预览，字体缺失可恢复，字幕不受影响 |
| ☑ U11 | [EditorWidthHandle](../../../scratch/src/components/editor/EditorWidthHandle.tsx)、ThemeContext | DiaryView 与 WidthHandles | 适配。参考 36、48、64 rem 的档位比例，采用 540、720、960 pt，附全宽和自定义。原生手柄支持拖动、吸附与双击复位 | EDIT-06。切换不改文字和历史，窄窗不溢出。保留原来的 720 pt 标准档 |
| ◐ U12 | [Editor](../../../scratch/src/components/editor/Editor.tsx)、[Frontmatter](../../../scratch/src/components/editor/Frontmatter.ts) | JournalPage、ManuscriptView | 暂缓整套 Tiptap。按原 FormatBar 复用 19 个 SVG 和 ToolbarButton，原生插入 Markdown。原位编辑、撤销与时间戳仍由原生维护 | EDIT-01、02。长稿切换不能改 Markdown，不能新增历史或丢失选区 |
| ☐ U13 | [CommandItem](../../../scratch/src/components/ui/index.tsx)、[CommandPalette](../../../scratch/src/components/command-palette/CommandPalette.tsx) | 日记菜单和 LibrarySearch，无统一面板 | 暂缓面板，日后原用 CommandItem。只注册实际可执行的日记动作，不接 Git、PDF 或其他 AI 服务 | EDIT-07。命令与日记分组，键盘可选，状态不允许时不能执行 |
| ☐ U14 | [App 的 focusMode](../../../scratch/src/App.tsx)、[AiEditModal](../../../scratch/src/components/ai/AiEditModal.tsx) | 侧栏显隐、原位编辑、[RevisionSheet](../../Sources/SoundCanvas/RevisionSheet.swift) | 沿用手动收栏与原生历史窗口。专注模式仅由用户触发。普通编辑和校对结果不套遮罩弹窗 | EDIT-04、08。编辑不变暗、不锁侧栏。历史可独立打开，正文原地查看差异 |

## 二、前端实现和接入顺序

| 编号 | 复用来源 | 集成动作 | 验收 |
| --- | --- | --- | --- |
| ☑ F01 | [组件入口](../../../scratch/src/components/ui/index.tsx)、[依赖版本](../../../scratch/package.json)、[cn](../../../scratch/src/lib/utils.ts) | 保留 React、Tailwind、clsx、tailwind-merge 和所需 Radix 依赖。先移除 CodeCopyButton 与 Toaster 两个再导出，按需打包到本地。记录来源提交、保留上游声明，核对图标和依赖许可 | 从锁文件构建，阻断 @tauri-apps 导入仍可运行，断网冷启动不请求外网，资源缺失可回到原生 |
| ☑ F02 | [ListItem 的 props](../../../scratch/src/components/ui/index.tsx)、[Recorder](../../Sources/SoundCanvas/Recorder.swift) | Swift 只发 ID、标题、摘要、短时间、选中、置顶和录音状态。Web 只回传选中、置顶、搜索、复制路径、新录音等限定动作和 ID。禁止传任意命令和路径 | 无效 ID、已过期回调、重复开始均无副作用。保存失败由 Swift 退回原选中 ID。日记内容只作为文本显示 |
| ◐ F03 | [platform](../../../scratch/src/lib/platform.ts)、[shortcuts](../../../scratch/src/lib/shortcuts.ts)、[应用菜单](../../Sources/SoundCanvas/App.swift) | 原用快捷键符号格式，按本地动作生成实际按键表。Swift 处理应用命令，Web 只处理本区域的键盘事件 | ⌘F、⇧⌘F、⌥⌘F、⇧⌘C 各只执行一次。选词优先，切回正文恢复光标 |
| ◐ F04 | [cleanTitle](../../../scratch/src/lib/utils.ts)、[plainTextFromMarkdown](../../../scratch/src/lib/plainText.ts) | 复用函数作为对比样例。标题清洗只用于显示。复制仍从 Swift 取当前原稿或草稿快照，保留必要的尾换行 | 含强调、链接、列表、代码、中文和末字的样例逐项比对。题目变化不改 ID，整篇 Markdown 原样复制 |
| ◐ F05 | [ThemeContext](../../../scratch/src/context/ThemeContext.tsx)、[NotesContext](../../../scratch/src/context/NotesContext.tsx) | 只复用必要字段，主题、置顶、宽度由原生保存。Web 重载后从 Swift 重建，不另写 .scratch 配置或同步全文 | 模拟 Web 进程退出、重开和主题更改。不丢草稿，播放和录音不中断，重开后状态一致 |

## 三、功能复用与边界

| 编号 | Scratch 有什么 | SoundCanvas 当前可复用什么 | 裁定与验收 |
| --- | --- | --- | --- |
| ◐ B01 | [笔记服务](../../../scratch/src/services/notes.ts)、检索、置顶与路径菜单 | [LibrarySearch、visibleFile](../../Sources/SoundCanvas/JournalTools.swift) | 沿用当前检索和文件解析。只返回最新稿，旧版不命中，置顶按 ID 保留，路径对应眼前版本。复测 FIND-01、03–05 |
| ☑ B02 | 查找、替换和格式工具 | [PageSearch](../../Sources/SoundCanvas/PageSearch.swift)、原生 NSTextView | 沿用原生文本范围、高亮和撤销。表情符号前后替换准确，保存仅增一版。复测 FIND-02、OUT-04 |
| ☑ B03 | [CodeCopyButton](../../../scratch/src/components/ui/CodeCopyButton.tsx) 使用 Tauri 剪贴板服务，另有导出菜单 | JournalOutput、JournalEditor.snapshot、系统另存面板 | 原用图标与反馈方式，沿用 Swift 输出。保留 ⇧⌘C 直接取纯文本。末字、取消导出及同名确认复测 OUT-01–03 |
| ☐ B04 | Editor.scheduleSave 等待 500 ms 并核对笔记 ID | JournalEditor、[Entry.revise](../../Sources/SoundCanvas/Diary.swift)、[CloseGuard](../../Sources/SoundCanvas/CloseGuard.swift) | 适配触发规则。草稿与正式历史分开，保留切篇前保存失败拦截。按 EDIT-03、SAFE-02、03 验收 |
| ◐ B05 | NotesContext 能提示外部修改，笔记改名可能改变 ID | Recorder.checkForUpdates、JournalEditor.changedOnDisk、RevisionSheet | 沿用锁、稳定 ID、版本与正文校验。原地修改和新增校对稿都能提示，脏稿禁止静默刷新，恢复生成新版本。复测 FIND-06 |
| ☐ B06 | [AI 入口](../../../scratch/src/services/ai.ts) 支持多种工具，无逐项接受流程 | Entry.proofread、现有 Codex 提示和发送确认 | 沿用纠错范围，拆开生成与落盘。差异预览是新增能力，不能直接套用上游编辑弹窗。按 EDIT-08 验收 |
| ☐ B07 | [单实例接收文件参数](../../../scratch/src-tauri/src/lib.rs)、[CLI 安装服务](../../../scratch/src/services/cli.ts) | [Command](../../Sources/SoundCanvas/Command.swift)、Recorder.select | 借用定位流程，继续按 ID，不引入任意文件打开。按 EDIT-09 验收 |
| ◐ B08 | 无对应的日记录音和实时转录链路 | [AudioCapture](../../Sources/SoundCanvas/AudioCapture.swift)、[LiveTranscriber](../../Sources/SoundCanvas/LiveTranscriber.swift)、[AppleCaptions](../../Sources/SoundCanvas/AppleCaptions.swift)、[SubtitleView](../../Sources/SoundCanvas/SubtitleView.swift) | 全部沿用。波形和实时字幕留在原生窗口，不逐帧传给侧栏。验证暂停、继续、静音、英文不反复翻译、尾句落盘和失败重试 |

## 采用条件

R-03 采用试验侧栏前，逐项把测量值、证据和决定填回下表。**只要会丢稿、误录、破坏中文输入或无法恢复，就切回原生侧栏。** 若两种实现体验相当而 Web 需要长期维护两套状态，保留原生界面，复用已核对的配色、尺寸、组件接口及用例。不要为每个按钮建立单独的 WebView。

| 检查项 | 同一机器、同一模拟库的比较方法 | 基线 / 试验 / 结论 |
| --- | --- | --- |
| 视觉与可用性 | 0、1、100 篇，760×550、930×660、1280×800，两种主题。对比截断、选中、焦点、拖动、深色和辅助功能 | [三档窗口与主题](../V0.7.1/README.md)，触控板和系统主题切换待验 |
| 输入与保存 | 中文组字选词、上下键、Esc、切篇、末字、磁盘冲突、历史及写入失败。重复操作不得丢字、双触发或锁栏 | 两版各切篇 100 次成功。保存失败保留草稿，实体输入法待验 |
| 资源及稳定性 | 同模型分别冷启动 5 次，记录窗口可操作时间中位数、主进程和 Web 子进程总内存、包体变化。连续切篇 100 次，检查内存是否持续增长。模拟资源加载失败与 Web 进程终止 | 中位数 341 → 766 ms，RSS 1872 → 1940 MiB。故障回退通过 |
| 语音回归 | [质量门禁](../../script/quality_gate.sh) 全过，同音频核对首字小于 3.5 秒、暂停两次、禁用幻觉样句和末句保存。另补实机麦克风与权限场景 | 合成回放、CLI 通过，实际麦克风与授权待验 |
| 代码复用 | 记录原样保留、修改和未采用的上游文件，检查是否避免重复实现列表、焦点或文件服务。说明新增依赖与后续升级成本 | [组件与来源](../../Sidebar/README.md)。复用范围先限侧栏，保留原生开关 |

第一批待验六项仍按原编号跟踪。集成前检查 [Scratch 的 MIT 声明](../../../scratch/README.md#license) 与图标来源。V0.7.1 已保留 Scratch 与图标许可，并将第三方依赖许可打入应用资源。
