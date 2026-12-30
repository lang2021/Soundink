# 新建笔记的标题与输入位置

V0.18.11，构建 67。从侧栏加号菜单或 Command-N 创建笔记，当前笔记目录需要可写。

展开后的命名模板提供初始标题。同名笔记在磁盘上分别使用 Plan.md、Plan-1.md、Plan-2.md，但初始正文标题和侧栏标题均为 Plan。侧栏预览已经优先读取首个标题。明确重命名继续使用既有手动标题行为。模板中主动使用的计数占位符仍正常展开。本次保留已有文件，不迁移其中的正文内容。

创建后，折叠光标位于标题下方的空白正文中。原生编辑器使用源码第二行。结构化编辑器使用标题后的段落；Markdown 解析器省略末尾空行时，会补充该段落。网页资源尚未就绪时会保留聚焦请求。输入第一句正文会保留标题。普通格式操作继续使用原有聚焦行为。

## 本地对标核对

核对的 Scratch 源码版本为 9a0cf13d1fa5c466bfeba0305835dfe22042f830。Rust create_note 生成文件名去重后缀，再通过 extract_title_from_id 从 final_id 生成初始标题，该函数将连字符替换为空格。Editor.tsx 消费新建笔记 ID 后调用 focusAndSelectTitle，选中首个标题。因此这份源码不能证明用户描述的无后缀、第二行光标行为。Soundink 按用户明确要求实现，同时保留独立的磁盘标识和从标题生成侧栏预览的机制。

## 原因与回归

Soundink 之前将去重后的文件名写入正文标题，并在创建后请求选中标题。现在文件名与正文标题使用不同的局部值。DiaryView 对新笔记请求正文聚焦，HybridEditor 在加载期间保留目标，ManuscriptTextView.requestBodyFocus 使用 UTF-16 行坐标。

JournalToolsTests.testSidebarNewNoteCreatesUniqueSiblingOutsideRecording 在同一目录创建三篇同标题笔记，核对文件名、标题、侧栏预览及原文件保留。ReadingTests.testNewTemplateNoteFocusesBodyBeforeFirstTyping 在真实 WebKit 中检查加载前聚焦请求及首次输入。ReadingTests.testNativeNewNoteBodyCaretUsesSecondLine 使用表情标题检查原生光标位置。上述测试由现有 UI 质量门禁执行。
