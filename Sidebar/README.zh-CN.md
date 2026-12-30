# Soundink 前端维护（中文审阅稿）

[English 正式版](README.md)

桌面前端位于本目录，构建为 macOS 应用内置的 WebKit 资源。参考 UI 来自 Scratch 1.0.1，提交为 9a0cf13d1fa5c466bfeba0305835dfe22042f830。复用组件保留 MIT 许可与图标声明。[组件许可](LICENSE) · [图标声明](src/components/icons/LICENSE)

V0.19.0 默认正文使用 `../ScratchPreview/Production.tsx` 与固定的上游 React 源码。本包管理侧栏／设置，保留旧正文作为回归基线。`script/build_sidebar.sh` 同时构建两包，桌面验收使用该入口。[正式编辑器](../docs/Reference-Editor.md)。

## 组件与职责

| 源码 | 职责 |
| --- | --- |
| src/components/ui | 复用的输入框、提示、选择框、按钮和列表组件，列表行包含当前选中语义。 |
| src/components/icons | 保留署名的侧栏、设置与格式图标。 |
| src/editor/Blocks.ts 与 editor.css | 代码块工具栏布局和语言选择样式参考 Scratch 9a0cf13 的 CodeBlockView.tsx 与 App.css，DOM NodeView 使用现有原生剪贴板桥接并接收回执。 |
| src/lib/utils.ts 与 src/theme.css | 公用样式组合，以及适配后的 Scratch 配色、滚动和间距。 |
| src/FormatBar.tsx 与 src/Typography.tsx | 单行 Markdown 格式栏，以及与当前编辑选区的桥接。 |
| src/SettingsPage.tsx 与 src/settings | 设置导航、文件夹、集成、外观和个人术语库，Swift 负责文件操作和持久化。 |
| src/main.tsx | 侧栏组合、拖动，以及侧栏、设置和格式栏的消息入口。 |
| src/editor 与 src/manuscript.ts | 结构化 Markdown 编辑、源码保留、图片引用、右键菜单、公式和图表接入。 |
| src/editor/LinkPreview.ts 与 Interactions.ts | 单行链接悬停操作及地址编辑，按标记范围定位，保留原有文字，使用现有原生剪贴板桥接。 |
| src/diagram.ts | 按需加载的 Mermaid 引擎入口。 |

稿件顶部的保存状态、窗口置顶、查找、源码和导出控件由 Sources/SoundCanvas/DocumentTools.swift 的原生 SwiftUI 实现。界面语言和偏好由 Swift 持久化，网页组件通过 LocalWebBridge 接收状态并发送动作，侧栏事件序号和文档身份校验会拒绝过期操作。

## 构建与验证

从仓库根目录执行构建入口。

```sh
./script/build_sidebar.sh
```

前端依赖由 Sidebar/package.json 和锁文件维护。构建先运行 TypeScript 检查，启用未使用局部声明和参数检测，然后生成 Sidebar.html、Manuscript.html、Mermaid.js 和第三方许可文本。打包时复制到应用资源目录，LocalWebBridge 加载内置资源，并通过结构化参数传递笔记内容。

前端变更使用项目的按需门禁。

```sh
./script/quality_gate.sh --plan
./script/quality_gate.sh
```

ReadingTests 覆盖编辑器、原生稿件工具和原生与网页提示衔接，SidebarTests 覆盖笔记列表、组件组合、文件夹交互和滚动。Tests/quality_plan_test.py 检查前端构建归属与退役的根目录网页入口。适配复用组件时保留源码许可声明。

早期组件复用计划和窗口对照记录保存在 V0.18.7 的仓库快照中。[历史 UI 记录](https://github.com/lang2021/Soundink/tree/V0.18.7/docs)

正文同时使用 @tailwindcss/typography 0.5.19、prose、prose-lg 与 dark:prose-invert，必须一起维护；只复制覆盖规则无法重现参考样式。ClipboardTests.testScratchTypographyReferenceMetricsAndTracking 约束实测展示值。
