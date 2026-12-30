# Scratch 正文预览 · V0.19.0 试验

[English 正式版](README.md)

这是使用 Swift WKWebView 宿主试用 Scratch 原版正文编辑器的独立 macOS 应用。已验收的编辑器同时接入[正式版 V0.19.0](../docs/Reference-Editor.md)。本独立宿主不注册 Markdown 打开方式，不加载语音模型，也不写入原始笔记。Production.tsx 是正式包装层；Preview.tsx 仍只编辑副本。

## 直接复用范围

upstream/ 保留 Scratch 9a0cf13 的 Editor、AppearanceSettingsSection、ThemeProvider、React NodeView、扩展和 UI 依赖的原始传递源码。upstream-manifest.json 记录 SHA-256，verify.py 拦截对这些文件的改动。源码许可证和 Vite 依赖许可均随应用打包。宿主适配放在 upstream/ 外，处理 Tauri 系统接口及 [V0.19.1 代码链接持久化修复](../docs/Code-Links.md)。解析、序列化、Sans／Serif／Mono、限制中文范围的 FontFace、Typography、公式和 beautiful-mermaid 均使用原版。正式版和预览共用狭义代码链接边界／序列化适配，不注入自定义视觉链接／高亮／颜色扩展。

## 运行

在工作树根目录执行：

```sh
./script/scratch_preview.sh --open
./script/scratch_preview.sh --open --note /absolute/path/to/example.md
./script/scratch_preview.sh --test
./script/quality_gate.sh --plan
./script/quality_gate.sh
```

首条命令构建 .build/scratch-preview/Soundink Scratch Preview.app，并使用 .build/scratch-preview/copies 打开。重建前正常关闭预览，脚本拒绝覆盖正在运行的预览。原文件路径及校验值只写入 .build，不进入源码仓库。多个 --note 参数可导入指定本地文件，窗口的「添加笔记副本」按钮通过系统选择器导入其他 Markdown，同时复制支持的本地图片／音频引用。目录内相对引用保持相对；绝对或越界附件引用重定向到对应副本命名空间并记录。预览的离线 CSP 阻止远程图片。

左侧选择副本，「字体与外观」打开原版 Scratch 设置，包含 Sans、Serif、Mono 和中文字体。中央正文及工具栏使用原版 Editor。修改只保存到已导入副本，切换及退出前刷新待保存文本。试验设置写入独立 settings.json，不写正式版偏好域。

## 隔离与回退

应用标识为 local.soundink.scratch-preview。宿主要求带标记的试验目录，Markdown 只允许写入登记副本，校验边界前解析符号链接。附件只从试验目录读取；图片选择器只授权选中的图片并复制。Markdown 导出固定写到试验目录 export.md。原版库管理、应用置顶和系统打印不在此次正文宿主接入范围内，没有映射正式文件操作；不支持的宿主命令明确报错。

退出预览即可回到未改动的正式版。试验副本是否保留，等确认价值后再决定。不要把本试验直接部署或合入 main 当成移植验收；接入正式版需要用户另行决定。

## 检查

preview 分组运行源码校验、Python 副本／隔离测试、TypeScript 与 Vite 构建、Swift 宿主编译签名及真实 WKWebView 验收。原生检查覆盖原版编辑器、表格／列表／引用／代码／链接样本、系统 Copy／Paste 响应链、撤销重做、切换及保存重开、三类字体、已加载的中文范围字体、原版图示、独立设置，以及目录越界／未登记文件／符号链接拒绝。测试恢复原剪贴板。私有笔记副本可通过 --test 后的 --note 提供，常规门禁不依赖它们。

Scratch 保存时会重新生成 Markdown，不保证源码逐字节相同。私有副本回读比较有意义的文本块、代码文字和链接目标，把空段落及原版空白归一化与内容丢失分开记录。本预览不证明 Scratch 的所有呈现及序列化边界都正确；失败保留在 acceptance.json，不得静默标记通过。

## 当前试验发现

已在本地检查四篇私有文档副本，其中两篇暴露原版序列化差异：链接文字包含行内代码时，保存回读可能丢失链接目标。宿主拒绝该次写入并显示提示，没有改写原版编辑器源码。未修改文档不会仅因切换而重写；撤销试验修改后可继续切换，退出时也可明确放弃未保存修改。因此当前交付用于视觉比较，尚未批准接入正式版。常规门禁验证保护行为，私有验收标记 passed_with_findings，不声称这些序列化边界已经修好。

## 代码链接修复 · V0.19.1

上方原版代码链接问题保留为历史证据。共享宿主适配层现已修复这些组合，包括反引号、表格空白和链接标题。真实私有副本修改／保存／回读通过，不再依赖拒绝保存；其他未知损失仍触发保护。见[实现与回归](../docs/Code-Links.md)。
