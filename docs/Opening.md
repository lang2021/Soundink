# 打开笔记 · V0.18.8（中文审阅稿）

[English 正式版](Opening.en.md)

## 当前加载路径

普通笔记加载 Manuscript.html，第一个 Mermaid 块通过 LocalWebBridge 请求内置的 Mermaid.js。并发图表共用加载 Promise，同一页面复用已加载的引擎。加载失败会显示错误并可重试，切换笔记会使旧图表输出失效。

同一个正文网页视图内，结构化编辑器按标题和段落的精确源码缓存解析后的 JSON。缓存按最近最少使用淘汰，上限为 1,536 个块或 256 Ki UTF-16 码元的键，超过 4,096 码元的块跳过缓存。每篇笔记都会准备完整源码校验、源码映射、图片解析、文档状态和撤销历史。

短笔记复用正文宿主。离开至少包含 600 个换行、超过 128 KiB 源码或带 Mermaid 围栏的笔记时，在文档边界重建宿主。切篇前按现有逻辑保存，事件代次校验拒绝旧图片和编辑器回调。Whisper 在录音需要时初始化。[模型生命周期](Model-Lifecycle.md)

## 验证

ReadingTests.testHybridEditorRoundTrip 验证渲染、图表加载与编辑往返，ReadingTests.testReusedEditorLoadsRelativeImagesFromCurrentNote 检查相对图片、短文复用、重内容宿主回收和源码保留。ReadingTests.testReclaimPolicyKeepsShortNotesAndRecognizesHeavyContent 覆盖回收边界策略。

早期启动实验和耗时保存在 V0.18.7 快照中各自记录的版本，复跑历史探针时使用对应版本。[早期实测](https://github.com/lang2021/Soundink/blob/V0.18.7/docs/Opening.md)
