# Scratch 文档交互功能地图 · V0.18.14

[English 正式版](Document-Interactions.en.md)

2026-12-27 · 对照 Scratch 9a0cf13，基于 SoundCanvas V0.12.1。原清单记录的是 V0.11.7 的观察。复用 Scratch 的 TipTap 扩展、代码语言配置和块公式行为。Swift 继续管理文件、录音和历史。

## V0.21.0 本地文件夹版本

设置→文件夹→版本控制与固定 Git 底栏提供独立于自动历史的正文手动提交。[功能地图与回归](Folder-Versions.md)覆盖初始化、变更／提交历史、逐篇恢复和每库归属。

## V0.19.0 正式版覆盖说明

默认正文已改用验收通过的原版 Scratch React 编辑器。[正式接入说明](Reference-Editor.md)定义现有入口、检查和本轮选择的原版行为。下方 V0.18.14 条目保留为前版渲染器基线，不能当作新版默认功能声明。ReferenceEditorTests 验证正式原版编辑器；原生笔记库、历史与音频检查继续适用。

## 验收记录

截至 V0.18.14，真实 WebKit 交互集中在 ReadingTests.testHybridEditorRoundTrip 和 ClipboardTests。独立文件样本在 JournalToolsTests 中。下表列出实际检查和适用范围。

| 编号 | 实现与验证 |
| --- | --- |
| D01 | 表格内查找、高亮、替换、单次撤销。回读逐字比较链接目标、对齐行和竖线。testNativeTableFindAndSourceSyntax 检查原生视图跳过链接目标，源码可查语法。 |
| D02 | 相对图片路径随正文和历史迁移。笔记库内允许共享，库外限定在原文目录。testDocumentPreviewAndSharedPictureMove 验证中文空格、同名、共享、恢复、符号链接越界、冲突和导出图片。 |
| D03 | 优先显示有效一级标题，保留文件名。摘要跳过 YAML、封面、标题和分隔线。手动命名优先。隔离窗口和 testDocumentPreviewAndSharedPictureMove 验证。 |
| D04 | 链接蓝色下划线；悬停同排展示地址、复制、编辑和删除，普通点击保留正文选字，⌘K 编辑，⌘点击由系统打开 HTTP 或 HTTPS。ClipboardTests 检查表格内格式、失效目标、撤销和窄视图。 |
| D05 | 复用嵌套任务列表，单击勾选。WebKit 检查任务状态和保存结果。 |
| D06 | 文件选择和截图粘贴都生成独立 PNG，异步读取。WebKit 实测粘贴后图片宽度和磁盘解码。 |
| D07 | 5×5 网格和单元格右键菜单，支持行列操作和切换表头。验证第三列右击、下方插行及撤销。 |
| D08 | 正文 500 毫秒、源码 300 毫秒停输保存。输入法组词期间等待。同一编辑会话合并历史。testCheckpointHistoryAndExternalConflict 验证连续保存和冲突。 |
| D09 | 前台监测当前版本文件，外部变更提示重载。独立窗口外部改稿确认提示，冲突测试保留草稿。 |
| D10 | 双链补全最多 10 项，重名显示目录并用路径区分。WebKit 验证输入和回车插入。 |
| D11 | ⇧⌘Enter 专注模式，保留录音控制和阅读宽度。testCommandPaletteAndFocusMode 验证切换前后宽度。 |
| D12 | 行首 /todo 和 /任务，代码、文首属性与组词期间跳过。WebKit 验证任务插入。 |
| D13 | ⌘P 面板按笔记和动作过滤。testCommandPaletteAndFocusMode 检查匹配和禁用状态。 |
| D14 | 先显示标题和摘要，全文结果去重合并。testHeadlineSearchBeforeFullText 用 200 篇样本验证。 |
| D15 | TipTap 选区反馈。WebKit 验证粗体词中间按钮状态。 |
| D16 | 最近打开右键保存副本。testCopyOutsideAndBatchMove 检查重名和原文保持。 |
| D17 | 代码块语言选择及复制。WebKit 验证代码控件显示。 |
| D18 | Mermaid 离线预览与源码切换。WebKit 验证本地图示像素宽度。 |
| D19 | KaTeX 块公式，点击重编，⌘Enter 应用，Esc 取消。WebKit 验证公式渲染及应用。 |
| D20 | 普通选区复制 Markdown，表格使用 TSV 纯文本及 HTML 切片，代码复制原文，内嵌输入框使用自身选区。ClipboardTests 验证顺序、剪切确认及撤销；整篇复制 HTML，WebKit 和 PDFKit 检查八列表格打印边界。 |
| D21 | 副本共享库内音频，图片独立复制。⌘、Shift 多选及拖动批量移动，失败列出未完成项。testBundledComponentsAndComposition 与 testCopyOutsideAndBatchMove 验证。 |
| D22 | 源码隐藏调宽柄，横向滚动，按可见段落定位。testSourceSwitchKeepsScrolledParagraphInView 验证原生第 60 段往返。 |

## 边界

结构化交互使用默认 TipTap 编辑器。原生回退保留基础 Markdown 编辑。图片迁移覆盖独立成行的本地引用，远程图片和目录外附件继续受读取边界限制。当前文件通过修改时间和大小检测变化。打印生成分页面的 PDF，长段落跨页时按纸张高度切分。实物打印和真实系统权限提示由本机环境决定。

错题本复查覆盖 MD-01、MD-02、UI-01、UI-02、REF-01 和 PRINT-01。此次新增的组合文档与打印问题已登记。样本全部在隔离目录生成。

## 链接与空白回归 · V0.18.14

前提是笔记由结构化编辑器显示。入口为正文或表格中的链接、格式栏链接按钮及 ⌘K。将鼠标移到链接上，出现单行地址和三个 SVG 按钮；地址过长时省略显示，完整值保留在原生标题提示中。复制写入链接地址；编辑打开地址输入框，应用或回车保存，Esc 取消；删除仅移除链接标记，保留文字、粗体及代码。相对地址与正文采用同一校验，脚本地址被拒绝。每次链接修改可单独撤销。鼠标移到工具条时保留；移出延迟关闭，滚动、窗口失焦、文档变化及销毁立即关闭。悬停不改变正文选区。

Scratch 9a0cf13 的 Editor.tsx 使用虚拟选区锚点与交互式 Tippy 地址编辑，App.css 提供 ⌘点击提示；本版本复用其编辑语义并按用户要求新增单行悬停工具条，未声称对标已有三个按钮。Swift 剪贴板、源文件映射和失效目标保护仍由 Soundink 维护。

验证入口为 ClipboardTests.testLinkHoverActionsTargetTableLinkAndPreserveMarks、testLinkPreviewDismissesStaleTargetsAndRejectsScriptEdits、testLinkInputClipboardPreservesBodyAndSupportsUndo，以及 testTableWhitespaceKeepsStructuredEditingAndExactSource。可在本地指定 SOUNDINK_TEST_TABLE_DOCUMENT 为私有副本路径运行 testLocalTableDocumentAcceptance，测试只修改隔离副本。常规 UI 门禁不依赖私有文件。

ClipboardTests.testAdjacentLinksWithSameURLKeepSeparateTitleRanges 检查地址相同、标题不同的相邻链接仍各自独立。ReadingTests 只检查可见弹层控件，排除隐藏的悬停按钮。

V0.18.15 排版基准及回归范围见[排版记录](Typography.md)。

从 V0.20.0 起，[本地 Git 历史](History-Storage.md)在应用数据目录支持原有自动历史与恢复流程。GitHistoryTests 增加迁移与故障覆盖。

表格连续浏览、全文搜索、编辑保存和重开由 ReferenceEditorTests.testContinuousTableSearchEditAndReopen 验证。见[大表格](Large-Tables.md)。
