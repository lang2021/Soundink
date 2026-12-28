# 打开笔记 · V0.17.4

切换笔记时富文本编辑器保留 WKWebView。每篇文档使用独立的 TipTap 编辑器和撤销栈。文档身份变化时重置搜索、滚动位置和待处理建议，即使正文相同也要重置。异步图片返回时检查文档代次。原生视图仍按文件区分。

正文加载 Manuscript.html，工具、设置和侧栏加载 Sidebar.html。两份资源都使用离线脚本哈希校验。构建号 53 起必须同时包含两份资源。运行界面与打包门禁。ReadingTests.testHybridEditorRoundTrip 检查撤销、搜索和源码保留。ReadingTests.testReusedEditorLoadsRelativeImagesFromCurrentNote 检查两篇正文相同、图片不同的笔记。

隔离窗口使用 135 篇合成笔记，关闭模型预加载，每组测三次。创建 Recorder 到首个标题出现的中位数从 471 降至 456 毫秒。短文切换从 146 降至 9 毫秒。约 25 KB、900 个块的长文从 269 降至 179 毫秒。计时不含系统启动应用的时间，无法据此判断冷启动提升。
