# Scratch 侧栏与格式栏

上游为本地 [Scratch](../../scratch) 1.0.1，提交 `9a0cf13d1fa5c466bfeba0305835dfe22042f830`。按 [上游 MIT 声明](../../scratch/README.md#license) 使用。构建只依赖本目录的源码和锁文件。

| 本地文件 | 与上游的关系 |
| --- | --- |
| src/components/ui/Input.tsx、Tooltip.tsx、Select.tsx、Button.tsx，src/lib/platform.ts | 原文件 |
| src/components/ui/index.tsx | 原 ToolbarButton、IconButton、ListItem，保留所需导出，列表行增加 aria-current |
| src/components/icons/index.tsx | 原 PlusIcon、SearchIcon、XIcon、PinIcon、MinusIcon、ChevronDownIcon 与格式栏的 19 个图标，以及 CircleCheckIcon、RefreshCwIcon、MarkdownIcon、MarkdownOffIcon、ShareIcon。保留 [Lucide 与 Feather 许可](src/components/icons/LICENSE) |
| src/lib/utils.ts、src/theme.css | 原 cn 函数和 App.css 的主题部分，直接复用 scrollbar-none、scrollbar-gutter-stable 与 html 的浅深色 color-scheme，省去未使用的排版插件 |
| src/FormatBar.tsx | 复用 Editor.tsx 的 FormatBar 排序、分组与 ToolbarButton，表格行列在同一行设置。原生 MarkdownAction 处理编辑 |
| src/Typography.tsx | 装载格式栏，字号和字间距已移至设置页 |
| src/DocumentTools.tsx | 复用 Editor.tsx 右上角五项操作的顺序、尺寸、IconButton 和 SVG。状态来自 Swift，导出直接打开系统另存面板 |
| src/SettingsPage.tsx | 适配上游 SettingsPage 的 256 px 导航、返回、固定页头、居中内容和分类快捷键。复用原图标、导航与键帽，内容由 Swift 端现有设置驱动 |
| src/settings/ | 适配 GeneralSettingsSection 的位置、命名和忽略列表，ToolsSettingsSection 的 CLI 操作，EditorSettingsSection 的配色和排版。Swift 负责本地文件和设置，保留 MIT 许可 |
| src/main.tsx、src/sidebar.css | 复用 Footer.tsx 的悬浮 IconButton 和 SettingsIcon，保留中文输入保护、焦点和状态交接 |

界面语言由 Swift 保存，src/language.ts 提供中英文控件标签，笔记内容和偏好设置的存储值保持原样。

执行 `./script/build_sidebar.sh` 构建独立资源。应用打包时将 HTML 和第三方许可放入 Contents/Resources。运行不需要 npm、Tauri、开发服务器或远程脚本。Sidebar.html 对脚本内容做哈希校验，阻止外部加载。所有标题、摘要通过 WebKit 的结构化参数传入，由 React 作为普通文本显示。

Swift 负责存储、排序、查找、编辑、录音与权限。组件发送动作和日记 ID，原生端根据当前状态校验并回传选中项。切篇和暂停时只发送状态变化，列表未变时复用最近一次数据。导航切换、录音状态改变或搜索框开关都会更新事件序号。陈旧的操作会被丢弃。

更新上游时保留版本号和改动说明，运行 `./script/quality_gate.sh`。功能对应关系见 [复用清单](../docs/V0.7.0/README.md)。
