# Soundink 开发协议（中文审阅稿）

[正式英文版](AGENTS.en.md)

## 开发前查错题本，交付前回填

项目共用一份[错题本《常见错误与回归》](docs/常见错误与回归.md)，覆盖所有模块，包括交互、复刻和对标。每次开发、排障和评审都执行以下步骤。

1. **动手前**按任务、症状和操作查错题本索引，阅读命中条目的历次记录。把防再犯检查写进本次验收计划。复刻时核对参考项目版本、实际操作和预期结果，标明用户要求保留的差异。
2. **发现问题时**先查同类历史。首次有复用价值就记，第二次必须建条或追加，第三次必须标明「累计 3 次」并落实防再犯措施。第四次起继续累加，解释上次措施为何失效。按[计次与升级规则](docs/常见错误与回归.md#计次与升级规则)处理。
3. **交付前**执行命中条目的相关检查，复发时在同一变更中更新索引、记录和回归入口。评审时核对次数有证据、措施已执行、结果可追溯。交付说明列出相关编号、验证结果和未验证项。未命中且未发现新问题时无需写空记录。

## 按影响范围运行 CI 与质量门禁

先判断改动涉及的功能和依赖，再选能覆盖风险的最小测试集。修复问题时先复现并运行对应回归。跨功能取并集，避免把同一组检查重复执行。不要为了单个按钮或文字调整重跑全部音频回放。

- 开发时用 `./script/quality_gate.sh --plan` 查看选择，再用 `./script/quality_gate.sh` 运行。默认覆盖相对 main 分叉点的提交、工作区和未跟踪文件。
- 合并钩子使用 `--staged` 检查待合入的索引。PR CI 使用 `--base <基线提交>` 比较合并结果。预览时把 `--plan` 放在第一个参数。
- 修改界面需检查相关交互。修改稿件存储需检查历史、冲突和回读。修改录音或识别链路需保留实时回放、暂停续录、防幻觉等回归。按需准备依赖。
- 全局影响、无法可靠界定影响、疑似跨模块回归或用户明确要求时，运行 `./script/quality_gate.sh --full`。必要时根据实际影响追加路径规则未覆盖的检查。不得通过缩小范围绕过失败或必需检查。
- 交付时说明实际运行及跳过的检查和理由。调整分组时同步更新 `script/quality_plan.py`、`Tests/quality_plan_test.py` 和本协议。

| 改动 | 默认验证 |
| --- | --- |
| 独立 ScratchPreview、启动及其测试 | 固定源码校验、副本边界测试、前端构建与独立原生 WebKit 验收；不部署正式版，不跑语音模型 |
| 文档和验收图 | Git 差异检查 |
| 合并钩子、CI、门禁脚本 | Shell 和 YAML 语法、门禁选择测试 |
| 本机 CD、打包脚本、Makefile、Soundink.command 与部署钩子 | 门禁语法、应用包与隔离升级、运行保护和回退测试，不操作真实安装 |
| 应用图标 | 复用界面检查的构建产物，在隔离目录检查签名、图标声明与十份图标资源 |
| 混合编辑器、侧栏、顶栏、滚动条、声音控件与回放、排版或设置 | 前端构建、WebKit、日记与历史 |
| 结构化剪贴板命令与审计复现 | 通过 UI 门禁运行前端构建、ClipboardTests、ReadingTests 和笔记历史检查 |
| 稿件编辑、搜索、历史 | 对应 Swift 稿件测试 |
| 本地校对与术语库 | 离线保护检查、Swift 校对与历史、WebKit 和应用内脚本。在部署机上将 SOUNDINK_TEST_REFINER 设为 Refiner/refine.py 的绝对路径，执行真实推理。 |
| 字幕显示 | 界面和字幕逻辑，使用小型 VAD，不跑大模型 |
| 录音、转录、识别桥接 | 字幕逻辑和语音回放，共享存储或桥接同时检查 CLI |
| 录音存储和 Markdown 音频引用 | 稿件历史、语音回放和 CLI，涉及显示时加跑界面检查 |
| CLI | 合成音频与命令行回归 |
| 已退役的根目录网页路径 | 退役检查与桌面前端构建 |
| Swift 包配置、未分类代码 | 全部桌面检查 |

表中为最低覆盖范围。项目根目录的 `script/quality_gate.sh` 是本地和 CI 的共同入口。桌面 npm 包由 Sidebar 维护，Tests/quality_plan_test.py 检查已退役的根目录网页入口，前端构建拒绝未使用的 TypeScript 局部声明和参数。

## 本机 CD

- 只保留一份当前安装包 `dist/releases/current/Soundink.zip` 和一个正式应用。仅在主仓库 main 发布。新包校验通过后替换旧包，清理经清单和哈希确认的旧发布包。临时预览使用独立标识，退出后清理。回退数据用普通文件保存。验收时核对 ZIP 数量、系统登记的应用、签名和 CLI。

- 发布目标为这台 Mac 上的 `~/Applications/Soundink.app`。[部署和升级指南](docs/Local-CD.md) 列出命令与失败处理。桌面发版在 `Sidebar/package.json` 维护 version 和递增的 macBuild，同步 package-lock.json 根版本。
- 主仓库启用本机 CD 后，正常合并会自动检查和打包。用 `make status` 确认安装结果，应用正在运行时只备好发布包。手动执行 `make deploy` 完成升级，禁止强退、直接覆盖正在使用的包或重写笔记目录。
- 只有基线、文件树与检查记录一致时才复用合并门禁。Git 合并成功不代表部署成功，发布前还应核对版本、签名、自检与回退点。

ScratchPreview 使用独立试验 npm 包和宿主，preview 分组不代表正式版 UI 改动。上游源码保持逐字节一致，宿主适配放在 upstream/ 之外。预览不得注册为 Markdown 默认程序，也不得指向正式笔记。

## 正式版参考编辑器

V0.19.0 起 ScratchPreview/upstream 同时是正式正文源码。修改共享上游、依赖清单、宿主适配及正式包装层，必须同时运行 preview 和正式 UI／笔记检查。`ReferenceEditorTests` 验证出包资源及原生剪贴板／存储桥；`ReadingTests` 和 `ClipboardTests` 保留前版渲染器回归基线，不能将旧夹具当作新版正式验收证据。来源指纹门禁同时约束两者。保留原生保存／错误保护、源码模式、录音投影及代际归属。序列化被阻止时，检查点、切换及退出都必须等待撤销或用户明确放弃。

GitHistoryTests 属于 journal 范围，共享 GitHistory 存储与 Diary 使用相同的录音／CLI 检查范围；该门禁覆盖旧历史迁移校验、失败回滚、不可变快照与本地 Git 历史。修改共享 Diary／AudioReference 时仍须运行录音回放和 CLI 检查。

FolderVersions／FolderVersionsTests 纳入 journal；FolderVersionModel、FolderVersionPanel、FolderVersionUITests 纳入 UI。手动库引用与自动逐篇引用分离。验收必须走设置开启／初始化、固定底栏、提交、预览与逐篇恢复，不能只用存储测试证明控件存在。库身份和边界比较前通过 FolderVersions.canonical 统一路径。

表格连续浏览、全文搜索、编辑保存和重开由 ReferenceEditorTests.testContinuousTableSearchEditAndReopen 验证。见[大表格](docs/Large-Tables.md)。

本地 UI 门禁通过 ReferenceEditorTests.testTallTableScrollReversalKeepsContentVisible 检查长表格落点快照。拖动流畅度另按 PERF-02 在正式窗口验收。
