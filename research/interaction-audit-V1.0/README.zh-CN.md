# 正文交互探针 V1.0

[英文正式报告](../../docs/Interaction-Audit-V1.0.en.md)说明范围、基线、发现、证据有效性和复现方式。[中文审核稿](../../docs/Interaction-Audit-V1.0.md)保持相同结论。XCTest 工具记录观察，check_results.py 在缺陷观察与预期不符时让复现返回失败。

从仓库根目录运行 ./research/interaction-audit-V1.0/run.sh。它临时放入 XCTest 源码，构建前端资源并运行隔离剪贴板探针，结束后恢复原剪贴板各数据格式。结果输出到 .build/interaction-audit，当前基线因已确认缺陷返回退出码 1。

keyboard.swift、rightclick.swift、source-repeat.swift 接收预览进程 ID 和输出 JSON 的绝对路径。它们需要独立且可访问的预览应用，并在隔离笔记目录中准备人工构造的 keyboard.md。脚本激活预览并发送定向原生事件，应与其他剪贴板测试顺序运行。归档快照使用人工样本。

这些是本地审计工具，各项修复实施时再将缺陷断言纳入常规测试。报告标明了受阻探针与待测场景。

V0.18.13 将四类问题的 ClipboardTests 纳入常规 UI 门禁，当前回放针对这些问题返回退出码 0。原始证据快照保留失败基线，after-V0.18.13 快照记录修复验证。keyboard-repair.swift 为原生预览脚本增加网址输入框的剪贴板和撤销检查。
