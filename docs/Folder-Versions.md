# 本地文件夹版本管理 · V0.21.0

[English 正式版](Folder-Versions.en.md)

设置→文件夹→版本控制复用 Scratch 的 Off/On 分段控件。每个笔记库独立记忆，切库和重启后保持。新库默认关闭；开启后初始化本地版本，返回笔记并使用侧栏底部的 Git 状态入口。初始化不会生成手动提交，也不替换原有自动历史。

底栏复用 Scratch 9a0cf13 的 GitBranchIcon、GitCommitIcon、尺寸、提示和整组分隔线布局。Git 状态入口打开右侧原生面板，有变更时提交图标进入同一流程，侧栏仍可使用。宽窗口停靠面板，窄窗口在正文控件下方显示抽屉，保留格式栏操作。面板增加变更、提交历史两页、逐行对比、可选提交说明及逐篇预览／恢复。这是 Soundink 新增面板：Scratch 的分支图标只显示状态，快速提交也没有提交历史浏览器。

## 两套历史各自负责什么

| 操作 | 笔记自动历史 | 文件夹手动版本 |
| --- | --- | --- |
| 编辑并自动保存 | 继续保存现有编辑会话检查点 | 相对最近手动提交继续显示待提交 |
| 提交更改 | 提交本身不修改自动历史引用 | 捕获列表中所有已保存正文，使用填写说明或带时间的默认说明 |
| 关闭 | 自动保存及单篇历史继续工作 | 隐藏 Git 控件、停止文件夹状态工作，保留提交 |
| 恢复笔记 | 保留恢复前正文，并新增一个历史版本 | 原提交不变；恢复结果不同于最近手动提交时，显示为待提交修改 |

手动版本只包含 Markdown 正文和引用文字。一份录音以当前正文作为一篇逻辑笔记，原稿／校对源稿不拆成独立笔记。图片、音频、模型、隐藏配置、忽略目录、符号链接及库外文件不被收集。恢复引用不能找回已删除的图片或录音，附件继续使用现有存储和缺失提示。

选择提交，再选择笔记，查看正文后点击恢复此笔记，由自有样式确认框指出目标。管理内移动后的笔记恢复到当前位置并重定位引用。已删笔记可重建为 Markdown；目标被占用则改名或取消，不覆盖其他笔记或共享附件。历史中的空白正文也可恢复，普通保存仍保留防误清空保护。

## 存储、发布与性能

FolderVersions 沿用应用自己的 History/history.git，新增 refs/heads/libraries/<uuid>/manual，与单篇自动引用分离。独立、带结构版本的 libraries.json 保存规范化路径、库身份和开启／初始化状态，旧自动历史写入不会抹去此索引。Git 提交中的清单记录逻辑笔记身份、展示路径、来源、移动位置、校验值及变化篇数；Git 树用 UUID 存放正文，含空格、中文、引号和换行的展示路径不会被当作命令。其他工具在笔记目录里的 .git、配置和索引不变，不增加远程、凭据或网络操作。

扫描严格读取每个符合范围的子目录，无法读取笔记或目录时停止操作，不把漏读当作删除。macOS 的 /var 与 /private/var 路径别名通过统一入口规范化，再检查范围和身份。录音正文必须是库内普通文件，不能是符号链接；正在进行的录音需结束后才能捕获完整的文件夹检查点。

提交或准备恢复前，当前编辑器先通过已有保存保护刷新。后台任务捕获库路径和身份，切库后的旧结果不能更新新库界面。捕获正文不可变，之后的新编辑仍待提交。发布先回读校验正文，再带旧头校验原子更新手动引用；失败时准备对象由 pending 引用保护，重试只替换私有 pending，不重写已发布历史。调用 Entry.revise 前退出存储锁，保持笔记锁→历史锁顺序。

只在文档／切库事件防抖后或手动刷新时扫描当前开启库。关闭时不执行 Git 状态扫描；关闭面板释放预览正文和提交列表，底栏刷新不加载历史正文。较早提交可继续分页加载；历史清单通过 git cat-file --batch 批量读取，提交摘要按头缓存。很长且差异较大的文字对比采用有界线性回退。手动提交复用空闲 Git 压缩，不改变语音模型、全局分配器或系统设置。

备份整个应用 History 目录及笔记／音频。程序回退保留这些数据，旧版不显示新的文件夹界面；不重跑或逆转 V0.20.0 的自动历史迁移。

## 功能与验证入口

| 入口或行为 | 实现 | 回归 |
| --- | --- | --- |
| 每库设置及旧库事件保护 | SettingsPage、FolderSettings、FolderVersionModel | FolderVersionUITests.testSettingsExposePerLibraryToggleAndRejectStaleRoot |
| 固定底栏与命令保护 | Sidebar main.tsx、SidebarState | FolderVersionUITests.testSidebarGitFooterVisibilityBoundsAndCommandGuards |
| 独立手动引用及附件排除 | FolderVersions | FolderVersionsTests.testAutosaveDoesNotCommitAndCapturedEditsStayPending、testOnlyLogicalTextAndReferencesEnterGitWithSpecialNames |
| 原生提交／预览／恢复 | FolderVersionPanel 及 model | FolderVersionUITests.testNativePanelAndModelCompleteCommitPreviewRestoreWithoutWebRenderer |
| 冲突、空稿、删除和移动 | FolderVersions、Entry.revise | FolderVersionsTests 的恢复、删除、移动及空稿场景 |
| 发布中断与路径别名 | 共用 Git 进程与路径规范化入口 | FolderVersionsTests.testPublicationFailureKeepsLastCommitAndPendingChanges、testPathAliasesShareLibraryAndNoteIdentity |

script/quality_gate.sh 在 journal 组加入 FolderVersionsTests，在 UI 组加入 FolderVersionUITests；Tests/quality_plan_test.py 明确映射新模块。共用 Diary／GitHistory 写入发生变化时，保留现有 audio／CLI 检查。交付采用本地门禁和副本可变验收，不需要远端 Actions。
