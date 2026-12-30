# 正文排版 · V0.18.15

[English 正式版](Typography.en.md)

**V0.19.0：** 默认正文已使用验收通过的原版 Scratch React 编辑器及 beautiful-mermaid，见[当前接入与边界](Reference-Editor.md)。下方旧实现和检查保留为历史回归记录。`ReferenceEditorTests` 验证正式正文，包括原版展示、矩形剪贴板、字体、图表 SVG、打印及存储保护。图表语法范围跟随固定原版渲染器，旧完整 Mermaid 引擎不再作为默认。

参考 Scratch 9a0cf13 的 App.css、context/ThemeContext.tsx 和 components/editor/Editor.tsx，依赖锁定 @tailwindcss/typography 0.5.19。Soundink 现将该依赖与 prose／prose-lg／dark:prose-invert 一起使用，保留离线编辑器和源码保留写入层。

在 15px、1.6 基准下，列表每级缩进 18.75px；引用使用斜体、字重 500、4px 边线、上下各 25px 外边距；页面内边距为上 32px、两侧 24px、下 96px。恢复参考换行和普通 pre 排版。代码 NodeView 保留本应用紧凑 SVG 控件，使用参考代码留白及完整等宽字体栈。表格与 Scratch 一样标记 not-prose，保留显式单元格规则。蓝色链接和悬停操作继续作为产品要求保留。

恢复完整无衬线、衬线、等宽字体回退栈，自选中文字体置于基础字体栈之前。保留现有字号、行高、字重、字间距、字体和宽度设置，不用另一个应用的保存宽度覆盖自定义值。默认字号 15、行高 1.6、粗体 600 原本已相同，保持不变。没有复制 Tauri 的本地字体文件加载流程，继续使用本应用现有 macOS 字体选项。

REF-01 第三次：此前只检查默认值和滚动尺寸，遗漏排版依赖、编辑器类及后续覆盖规则。1.5em 缩进覆盖了复制的 1.25em；用零散补丁替代基础排版，也丢失了引用强调、引号和间距。此次移除这些替代规则，复用完整基础。

ClipboardTests.testScratchTypographyReferenceMetricsAndTracking 在现有 UI 门禁中检查真实打包 WebKit 内容。独立参考测量覆盖正文、标题、三级列表、有序起点 8、引用尺寸和引号、代码留白及表格内边距；另验证自定义 1.5px 字距及暗色／RTL 冒烟行为，不修改用户设置。原有编辑器、剪贴板、Mermaid、笔记和历史回归继续执行。这不代表所有系统字体、自定义主题、实窗尺寸和原生回退都已逐像素一致。

修复后，700×1000 受控浏览器样本的 17 类元素、15 项计算属性均相同，剩余差异为零，控制台无错误；真实打包 WebKit 参考尺寸测试也已通过。受控比较不代替所有双应用实窗布局的验收。
