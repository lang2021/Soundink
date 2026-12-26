# SoundCanvas 语音日记

## 需求重述

我想用说话代替手写日记。每次点击开始都创建一篇日记，记录本地日期、星期和时间。录音时显示随声音变化的波形。允许反复暂停、继续，使用本机的 whisper.cpp 和 large-v3-turbo 边录边转录中文和英文，结束时保存一份可回放的录音。文字稿保存为 Markdown，Agent 可以按日记 ID 查阅。由我决定是否通过 Codex CLI 校对。只改明显的识别错误、语病和标点，保留原意和说话方式，保留原稿。

## 三种使用场景

- **语音日记**以一篇日记为单位，录完后再读、听或交给 Agent。日期、星期、暂停续录和按篇查阅都指向这个场景。
- **实时字幕**要求说话时立刻看到文字，重点在延迟和字幕更新。原项目的字幕组件属于这个场景。
- **语音输入法**把听到的文字直接填进当前应用，重点在光标和输入焦点。

本版把实时字幕用在语音日记里。录音时先用 Silero 判断人声，按约 1.25 秒的间隔识别当前句子。连续两次识别一致的开头会显示在屏幕上，句末补齐余下内容。每句独立判断中文或英文，句内沿用首次判定。暂停时停止采集，继续时接在原文后面。结束后按人声片段重新识别，保存原稿。

## 开发时可以直接使用的术语

1. **本地自动语音识别（ASR）**把音频在本机转换成文字。对应你已有的 1.6 GB 模型。可以要求 Agent 用 whisper.cpp 加载 large-v3-turbo，按句判断中英文。[whisper.cpp](https://github.com/ggml-org/whisper.cpp) · [Whisper 模型](https://github.com/openai/whisper)
2. **暂停和续录**让同一个录音器在暂停后接着写入原文件。对应反复停下来思考。可以要求 Agent 检查连续三次暂停后仍能播放整篇录音。[AVAudioRecorder.record](https://developer.apple.com/documentation/avfaudio/avaudiorecorder/record()) · [pause](https://developer.apple.com/documentation/avfaudio/avaudiorecorder/pause())
3. **文件转录**在录音结束后读取完整音频。对应整稿校正和失败重试。可以要求 Agent 在转录失败时保留 WAV 并提供重试。[whisper-cli](https://github.com/ggml-org/whisper.cpp)
4. **非交互式 CLI**让程序通过命令直接传入任务、取回结果。对应 AI 校对。可以要求 Agent 通过标准输入提交正文，把最终回答写入单独的校对稿。[Codex exec](https://learn.chatgpt.com/docs/non-interactive-mode)
5. **机器可读输出**用固定字段让 Agent 解析日记列表。对应按日期查找文稿。可以要求 Agent 让 list 返回 JSON，read 返回 Markdown，错误写入标准错误流。[Command Line Interface Guidelines](https://clig.dev/)
6. **Markdown 文档**用纯文本保存标题和正文。对应日期、星期、时间和文字稿。可以要求 Agent 把开始时间写在一级标题里，方便 Obsidian 打开。[CommonMark](https://commonmark.org/help/) · [Obsidian](https://github.com/obsidianmd/obsidian-help/blob/master/en/Files%20and%20folders/Manage%20notes.md)
7. **时域波形**沿时间轴显示声音振幅。对应 SoundCanvas 原有的发光线条。可以要求 Agent 让波形随录音滚动，暂停时冻结。[MDN](https://developer.mozilla.org/en-US/docs/Web/API/AnalyserNode/getByteTimeDomainData)
8. **峰值电平**表示采样时声音的最大强度。对应桌面版波形的高度。可以要求 Agent 每秒读取 40 次峰值，用左右滚动的对称线条显示最近四秒的声音。[AVAudioRecorder.peakPower](https://developer.apple.com/documentation/avfaudio/avaudiorecorder/peakpower(forchannel:))

## 可以借用的做法

- 录音软件 Audacity 用录音电平帮助用户判断麦克风是否收到声音。这里借用电平反馈和暂停续录，省去多轨混音和剪辑。[Audacity](https://manual.audacityteam.org/man/recording.html)
- 笔记软件 Obsidian 直接打开独立的 Markdown 文件。这里借用可携带的文档格式，增加录音回放以及原稿、校对稿的对应关系。[Obsidian](https://github.com/obsidianmd/obsidian-help/blob/master/en/Files%20and%20folders/Manage%20notes.md)
- 命令行工具用标准输出传递内容、用退出状态报告成败。这里借用机器可读输出和非交互调用，录音仍由人在桌面窗口里控制。[CLI Guidelines](https://clig.dev/)

## 使用和数据

首次开始录音时，macOS 会请求麦克风权限。点击「结束录音」后，可以回放录音。若转录失败，选中该条记录后点击「转录」重试。应用保留音频、原稿和校对稿。校对前会确认是否通过 Codex 将正文发送到当前模型服务。校对结果可能有误，可切换回原稿核对。

每次录音建立独立目录，默认在 `~/Library/Application Support/SoundCanvas/Diaries`。文件包括 `audio.wav`、`started`、`original.md` 和按需生成的 `corrected.md`。录音中的条目会在结束后出现在 CLI 列表里。

```sh
soundcanvas list
soundcanvas read <id>
soundcanvas read <id> --raw
soundcanvas transcribe <id>
soundcanvas correct <id>
```

list 返回按时间倒序的 JSON 数组。status 为 audio、transcribed 或 corrected。current 是当前稿件的本地文件 URL，其他文件字段为本地文件 URL，按状态判断文件是否已生成。read 读取当前稿件，--raw 读取原稿。transcribe 用于重试，correct 会通过 Codex 发送正文。两条写入命令成功时输出生成的文件路径，失败返回非零退出码。

## 编辑和版本历史

点击「复制」把当前显示的整篇 Markdown 放进剪贴板。点击「编辑」在正文原位修改，点击「保存」或按 ⌘S 生成新版本。「取消」放弃本次修改。切换日记或开始录音时自动保存有变化的稿件。「历史」可以预览旧稿，恢复时另存一版。每次保存是一个回撤点，编辑过程中可用 ⌘Z 撤销输入。

CLI 的 read 默认读取最新编辑稿，其次是校对稿和原稿。--raw 始终读取原始转录。

## 构建

当前 Homebrew 的 whisper.cpp 动态库要求 macOS 26 或更高版本。构建需要 Swift 5.10 或更高版本。运行 `./script/build_and_run.sh` 构建并打开项目内的应用，或用 `./script/build_and_run.sh --install` 安装到 ~/Applications 并在 ~/.local/bin 创建 soundcanvas 命令。

实时和最终转录都使用 Homebrew 的 libwhisper 和 ggml 动态库。默认模型在 ~/.cache/whisper-cpp/ggml-large-v3-turbo.bin。构建脚本通过 script/prepare_vad.sh 下载并校验 Silero v6.2.0 人声检测模型，默认缓存到同一目录。SOUNDCANVAS_VAD 可指定该模型的位置。可用 SOUNDCANVAS_MODEL 指定模型路径，SOUNDCANVAS_DIR 指定日记目录，SOUNDCANVAS_CODEX 指定 Codex CLI 路径。校对需要已配置的 Codex CLI。

## 质量门禁

执行 `./script/quality_gate.sh`。脚本通过 macOS 的 Samantha 和 Tingting 生成中英样本，加入四秒低电平尾音，在独立临时目录测试。需要本地模型、Python 3.9 或更高版本及上述系统语音。

门禁检查首条字幕在五秒内显示、录音中至少三次更新、两次暂停续录、WAV 帧数一致、逐次字幕没有中英文反复切换及虚构推广语。另检查静音、前缀确认、录音锁、失败重试和原稿读取。任何检查失败都会返回非零状态。

本地合并通过 `.githooks/pre-merge-commit` 运行同一脚本。新克隆可运行 `git config --local core.hooksPath .githooks` 启用。GitHub PR 工作流在 `.github/workflows/quality.yml` 中。测试录音只使用合成语音。

## 参考实现

- [Handy 的人声检测](https://github.com/cjpais/Handy/blob/main/src-tauri/src/audio_toolkit/vad/smoothed.rs) 使用前置缓冲和延迟结束，减少短句被截断。
- [WhisperStreaming 的 LocalAgreement](https://github.com/ufal/whisper_streaming/blob/main/whisper_online.py) 比对两次识别的最长共同前缀。这里按字符比较，兼容中文。
- [whisper.cpp](https://github.com/ggml-org/whisper.cpp/blob/v1.8.7/include/whisper.h) 提供流式 Silero 检测接口。音频保存完整，静音过滤只作用于识别输入。
