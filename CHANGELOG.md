# V0.2.0 · 2026-12-26

- 录音时实时显示文字，后台预加载 whisper.cpp 模型，每约 1.25 秒更新一次。暂停后可接续录音和文字。
- 同一份麦克风数据写入 WAV 并用于识别，结束后根据完整录音校正 Markdown 原稿。
- 使用 Homebrew 的 libwhisper 和 ggml 动态库，当前构建要求 macOS 26。

# V0.1.0 · 2026-12-26

- 新增 macOS 语音日记，支持录音、反复暂停续录、峰值波形和回放。
- 结束后以 whisper.cpp large-v3-turbo 本地转录，生成带日期、星期和时间的 Markdown。
- 新增 soundcanvas CLI，支持列表、读取、重试转录和按需调用 Codex 校对。原稿与校对稿分别保存。
