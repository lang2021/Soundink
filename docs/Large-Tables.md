# 连续表格 · V0.21.3

[英文正式稿](Large-Tables.en.md)

Scratch 编辑器用一个滚动区域展示全文。搜索、选择、撤销和打印覆盖全文。宿主通过比较不可变编辑器文档检测变化，保存校验包含行边界、单元格类型、跨度和文本。

运行 ReferenceEditorTests.testContinuousTableSearchEditAndReopen 检查 350 行样本。将 SOUNDINK_TABLE_BENCH 指向本地清单，运行 ReferenceEditorTests.testLargeTablePrivatePerformanceProbe 在副本中核验 4,459 行和原文字节。1,889,380 字节的清单用时 2.61 秒，含 600 毫秒夹具等待。正文 WebContent 进程采样峰值 RSS 为 592 MiB。此次单次测量使用连续编辑器，排除了无障碍遍历。前一版分页用时 1.08 秒，内存 146 MiB。全文渲染增加了内存占用和延迟。

V0.21.2 基线和 V0.21.3 都渲染了 4,459 行。副本测试记录到 WKWebView 首张快照为止的时间，排除夹具等待。每版各测一次，优化前为 2.07 秒和 579 MiB 峰值 RSS，优化后为 2.05 秒和 580 MiB。30 次模拟滚动事件的主线程同步派发时间从 16 毫秒降到计时器分辨率以内，延后执行的定位更新另计。测试检查可见锚点，禁止读取整张表的文字并核对字节。原生标题查询只读取预览前缀，完整预览仍检查末尾的音频引用。
