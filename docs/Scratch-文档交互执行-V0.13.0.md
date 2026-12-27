# Scratch 文档交互执行记录 · V0.13.0

2026-12-27 · 对照 Scratch 9a0cf13，基于 SoundCanvas V0.12.1。原清单记录的是 V0.11.7 的观察。复用 Scratch 的 TipTap 扩展、代码语言配置和块公式行为。Swift 继续管理文件、录音和历史。

## 验收记录

真实 WebKit 交互集中在 ReadingTests.testHybridEditorRoundTrip。独立文件样本在 JournalToolsTests 中。下表列出实际检查和适用范围。

| 编号 | 实现与验证 |
| --- | --- |
| D01 | 表格内查找、高亮、替换、单次撤销。回读逐字比较链接目标、对齐行和竖线。testNativeTableFindAndSourceSyntax 检查原生视图跳过链接目标，源码可查语法。 |
| D02 | 相对图片路径随正文和历史迁移。笔记库内允许共享，库外限定在原文目录。testDocumentPreviewAndSharedPictureMove 验证中文空格、同名、共享、恢复、符号链接越界、冲突和导出图片。 |
| D03 | 优先显示有效一级标题，保留文件名。摘要跳过 YAML、封面、标题和分隔线。手动命名优先。隔离窗口和 testDocumentPreviewAndSharedPictureMove 验证。 |
| D04 | ⌘K 和普通点击打开链接编辑，⌘点击交给系统打开 HTTP 或 HTTPS。WebKit 验证选中文字添加和移除链接。 |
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
| D20 | 选区复制 Markdown，整篇复制 HTML，系统打印。WebKit 验证选区语法、八列表格末列与图片，PDFKit 验证纸张宽度和打印操作。 |
| D21 | 副本共享库内音频，图片独立复制。⌘、Shift 多选及拖动批量移动，失败列出未完成项。testBundledComponentsAndComposition 与 testCopyOutsideAndBatchMove 验证。 |
| D22 | 源码隐藏调宽柄，横向滚动，按可见段落定位。testSourceSwitchKeepsScrolledParagraphInView 验证原生第 60 段往返。 |

## 边界

结构化交互使用默认 TipTap 编辑器。原生回退保留基础 Markdown 编辑。图片迁移覆盖独立成行的本地引用，远程图片和目录外附件继续受读取边界限制。当前文件通过修改时间和大小检测变化。打印生成分页面的 PDF，长段落跨页时按纸张高度切分。实物打印和真实系统权限提示由本机环境决定。

错题本复查覆盖 MD-01、MD-02、UI-01、UI-02、REF-01 和 PRINT-01。此次新增的组合文档与打印问题已登记。样本全部在隔离目录生成。
