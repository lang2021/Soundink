# SoundCanvas 语音日记

[Scratch 界面与功能融合清单](docs/Scratch-界面与功能融合清单.md) · [V0.6.0 查找与导出](docs/V0.6.0/README.md) · [V0.5.0 界面与验收记录](docs/V0.5.0/README.md)

## 需求重述

我想用说话代替手写日记。每次开始可以选择新建笔记或追加到当前笔记，记录本地日期、星期和时间。录音时显示随声音变化的波形。允许反复暂停、继续，使用本机的 whisper.cpp 和 large-v3-turbo 边录边转录中文和英文，结束时保存一份可回放的录音。文字稿保存为 Markdown，Agent 可以按日记 ID 查阅。由我决定是否通过 Codex CLI 校对。只改明显的识别错误、语病和标点，保留原意和说话方式，保留原稿。

## 三种使用场景

- **语音日记**以一篇日记为单位，录完后再读、听或交给 Agent。日期、星期、暂停续录和按篇查阅都指向这个场景。
- **实时字幕**要求说话时立刻看到文字，重点在延迟和字幕更新。原项目的字幕组件属于这个场景。
- **语音输入法**把听到的文字直接填进当前应用，重点在光标和输入焦点。

## 从 Finder 打开 Markdown

将 SoundCanvas 设为 Markdown 的打开方式后，双击本地 UTF-8 的 `.md` 或 `.markdown` 文件会唤起同一个主窗口，左侧切到「最近打开」，右侧显示文件。一次打开多篇时，最后一篇排在最上方。录音进行中或当前草稿保存失败时，等到可以安全切换后再打开。

库外文件在当前笔记库的最近记录中按完整路径区分。编辑会保存到原文件，旧版保存在文件旁的 `.soundcanvas-history`。库外文件不参与笔记库中的移动、重命名、删除和追加录音。新录音仍保存到设置的笔记库，直接打开的录音原稿和历史版本只读。

## 阅读与布局

拖动正文左、右留白中的竖线，居中调整阅读宽度。接近 576、768 或 1024 时自动吸附，双击竖线恢复 768。侧栏分界线单独调节侧栏宽度。

普通管线表格按列排版。图片请使用独立一行的 Markdown 图片引用，附件放在笔记所在目录或子目录中。外部网络图片不会自动下载。文首 YAML 以紧凑属性块展示。点击预览行可编辑该行，使用右上角 Markdown 源码按钮可查看完整语法。

[V0.7.6 实窗截图](docs/V0.7.6/README.md)。点击正文即可输入，点到正文外自动保存。日期栏下方的 19 个格式按钮直接操作选中文字。再次点击粗体或列表可取消所选格式。表格在同一行选尺寸，图片与链接插入 Markdown 引用。

点击侧栏顶部的「笔记」或按 ⇧⌘O 切换到「最近打开」。再次点击回到笔记。打开历史按文件夹独立保存，不影响置顶顺序。拖动侧栏分隔线调宽，双击恢复默认宽度。

「设置 → 外观 → 排版 → 恢复默认」使用 [Scratch 默认排版](docs/V0.9.1/README.md)。系统无衬线字体，中文跟随系统，正文 15 号，字间距 0，行距 1.6，标题半粗，标准宽度，缩放 100%。

点侧栏固定底栏右侧的滑杆图标或按 ⌘, 打开[设置](docs/V0.9.0/README.md)。按 ⌘1 至 ⌘5 切换文件夹、集成、外观、快捷键和关于。点击返回箭头、按 Esc 或再按 ⌘, 返回。侧栏收起时齿轮出现在日期栏。

- 文件夹可选择和打开本地笔记位置，配置新笔记和录音的名称模板及忽略列表。更换位置不会移动原文件。普通 Markdown 笔记修改前会在同级隐藏目录 .soundcanvas-history 保留历史。
- 集成可选择实时字幕模型、管理 soundcanvas 命令。外观里可切换简体中文或 English，并调整主题和配色、字体、字号、字间距、字重、行距、文字方向、正文宽度、界面缩放和声波样式。显示设置不会改动原文。
- 按 ⌘/ 或在设置中查看快捷键。⌘N 新建笔记，⇧⌘N 开始录音，⌘B、⌘I、⌘K 对应粗体、斜体和链接。⌘=、⌘− 和 ⌘0 控制界面缩放。

在[设置 → 文件夹 → 显示文件夹树](docs/V0.11.1/settings.png)选择「关」或「开」。默认开启。关闭后，所有可见笔记在[平铺列表](docs/V0.11.1/flat.png)里按时间从新到旧排列，置顶笔记优先。加号直接新建笔记，拖入文件夹的操作暂停。开关会自动保存，重新开启时恢复各笔记库的折叠状态。切换不会移动文件。

开启文件夹树后，点侧栏加号，展开[新建菜单](docs/V0.10.3/menu.png)。选择「新建文件夹」，输入名称并按回车，侧栏会展开并选中新目录。点击文件夹这一行即可展开或收起，折叠状态按笔记库保存。最近打开和全局搜索仍可跨文件夹查看笔记。

右击[文件夹](docs/V0.11.3/folder.png)或[笔记](docs/V0.11.3/note.png)，选择「重命名…」。输入框会选中原名称，回车确认，Esc 取消。普通笔记改磁盘文件名，自动保留 Markdown 扩展名和编辑历史。录音笔记单独保存显示名称，原始录音、转录正文和记录 ID 保持不变。两种方式都不会改写正文标题。文件夹改名会更新侧栏中所有下级项目的路径，其他文档中指向旧路径的链接需自行检查。

右击展开或收起的文件夹，打开右键菜单。可将文件夹置顶到同级文件夹前面、取消置顶或复制完整路径。选择「移到废纸篓…」后，[确认框](docs/V0.11.2/confirm.png)会显示侧栏中该目录及子目录的笔记总数。确认后整个文件夹都会移到系统废纸篓，包括隐藏文件和录音。按 Esc 取消。暂停追加录音时，包含录音或目标笔记的各级文件夹都不能删除。

在「笔记」里按住一篇笔记[拖到文件夹](docs/V0.11.0/drag.png)，看到高亮后松手，目标文件夹会[展开](docs/V0.11.0/tree.png)。拖到侧栏顶部可移回根目录。拖动会移动磁盘上的文件，保留置顶、最近打开和修改历史。同名冲突会取消移动。录音笔记整包移动，普通 Markdown 的音频留在原处并更新卡片引用，其他相对链接需自行检查。暂停中的录音和它的追加目标暂时不能拖动。

选择「新建笔记」或按 ⌘N，在当前浏览的文件夹新建 Markdown，选中标题即可输入。未指定目录时沿用当前笔记的父目录，没有选中笔记时使用设置里的笔记根目录。默认名称是「未命名」，同名时自动添加序号。修改默认标题后侧栏显示新标题，文件路径保持不变。暂停录音时也可新建笔记。

点日期栏的麦克风图标或按 ⇧⌘N，选择「新建笔记」或「追加到当前笔记」。追加的音频在笔记旁的 .soundcanvas-recordings 子目录，转录时间和文字追加到末尾，历史保留原文。[录音时](docs/V0.7.9/README.md)格式栏收起，稿件按钮留在原位并变浅。正文顶部显示声波、时长、暂停和结束按钮，下方显示实时字幕。暂停时波形冻结变灰，点击「继续」恢复。保存完成后恢复稿件工具，原位显示播放器。

[暂停后](docs/V0.7.10/README.md)可以在侧栏切换、编辑和回放其他日记。点标有「已暂停」的日记或日期栏的暂停图标返回，再点「继续」。同一时间只能有一条未结束的录音。关闭窗口或按 ⌘Q 时，有未结束的录音会显示「结束录音并退出」和「取消」。退出后无法续录。

回放时，点击左侧播放或暂停。右侧显示已播时间和总时长。点击或拖动声波可定位，已播放部分变色。右键点波形，或在「设置 → 外观 → 声波样式」切换柱状波形与脉冲曲线。滚动和切换源码时播放器固定在正文顶部。切换到另一篇会停止回放。

阅读时顶栏保留录制时间，正文优先使用自定义标题，也可从短句生成标题。单段很长且没有合适断句时，按普通正文显示。仅查看不改写文件，标题修改不会改变日记 ID 或音频路径。

## 找稿、改稿和导出

右上角的圆圈对勾表示已保存，实心小点表示尚未保存。橙色刷新图标表示发现外部修改，红叉表示保存失败。

| 操作 | 方法 |
| --- | --- |
| 搜索全部笔记 | ⇧⌘F 或侧栏放大镜。搜索录制日期、标题和最新保存的正文。用上下键选中结果，回车进入正文，Esc 返回列表。在搜索框按 Esc 清空，再按一次退出 |
| 窗口置顶 | 点右上角图钉，让主窗口保持在当前桌面的普通窗口上方。图钉变为实心，再点一次取消。切换笔记或录音时保留，退出应用后重置。 |
| 笔记或文件夹置顶 | 右击侧栏里的笔记或文件夹，选择「置顶」或「取消置顶」。只改变列表排序。 |
| 篇内查找 | 右上角放大镜或 ⌘F。回车跳到下一处，⇧回车跳到上一处。Esc 退出 |
| 查找与替换 | ⌥⌘F 打开当前稿的原位编辑。可替换一处或全部，⌘Z 撤销，⌘S 保存。原稿只读 |
| 切换 Markdown 源码 | 点右上角的 Markdown 图标或按 ⇧⌘M。可直接编辑当前版本的完整源码，包含录音日期。再点一次返回排版视图。切换前会自动保存修改 |
| 复制整篇 | 单击顶栏复制按钮取 Markdown，⇧⌘C 取纯文本。两者都包含录制时间，编辑中可直接取草稿 |
| 移到废纸篓 | 在笔记或最近打开中右击并确认。Esc 取消。录音笔记移动整个笔记文件夹，普通笔记只移动 .md 文件。暂停录音和追加目标受保护。系统无法移到废纸篓时保留原件并提示错误 |
| 复制路径 | 右键点击侧栏中的日记，复制已保存的 Markdown 路径 |
| 导出 | 点击右上角导出图标，或在系统菜单栏选「日记」→「导出 Markdown…」。可另存未保存的内容，请选择日记库以外的位置 |

应用回到前台时会检查外部更新。若 Agent 或其他程序改过当前文件，点「重新载入」读取新版本。若保存冲突，请先复制或导出保留草稿，再确认放弃本地修改并重新载入。

## 使用实时字幕

录音前在「设置 → 集成 → 转录模型」选择字幕引擎。默认「Whisper · 自动」按人声片段判断中英文，适合中英文混说。偏好更快反馈时，可选「Apple · 中文」或「Apple · 英文」。Apple 模式每次录音只指定一种主要语言，使用系统本地语音资源，资源不可用时自动使用 Whisper。选项会记住。

点击开始，等状态显示「正在听」再说话。Whisper 每约 1.28 秒尝试更新一次，末尾浅色字是可能变化的草稿，连续两次一致的前缀变亮。Apple 模式收到最终结果时变亮。向上滚动时字幕继续更新，阅读位置留在原处。滚到底部或点「回到实时」重新跟随。暂停时停止采集，继续时接在原录音后面。

停录先处理尾句，最多等 15 秒。Whisper 检查每个人声片段是否有文字。Apple 额外检查词的时间范围是否覆盖检测到的人声。两者都核对录音帧数。若不完整或超时，用 Whisper 重新处理整段录音。该检查无法判断每个词是否准确。手动重跑可点「历史」旁的「…」，用 Whisper 另存一版。内容相同时不会重复创建版本。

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

首次开始录音时，macOS 会请求麦克风权限。点击「结束录音」后，可以回放录音。若转录失败，弹窗提示后可直接写字。新建时得到空白笔记，追加时原笔记保持不变。原音频留在本地，不显示失败卡片。应用保留音频、原稿和校对稿。需要校对时可使用 CLI 的 correct 命令，正文会发送到 Codex 配置的模型服务。可用 read --raw 核对原稿。

每次录音都在「设置 → 文件夹」选中的位置建立独立子目录。自选位置不可用时会停止创建并提示检查，切换目录不会搬动已有录音。默认在 `~/Library/Application Support/SoundCanvas/Diaries`。文件包括 `audio.wav`、`started`、`original.md` 和按需生成的 `corrected.md`。录音中的条目会在结束后出现在 CLI 列表里。

```sh
soundcanvas list
soundcanvas read <id>
soundcanvas read <id> --raw
soundcanvas transcribe <id>
soundcanvas correct <id>
```

list 返回按时间倒序的 JSON 数组。status 为 audio、transcribed 或 corrected。current 是当前稿件的本地文件 URL，其他文件字段为本地文件 URL，按状态判断文件是否已生成。read 读取当前稿件，--raw 读取原稿。transcribe 用于重试，correct 会通过 Codex 发送正文。两条写入命令成功时输出生成的文件路径，失败返回非零退出码。

## 录音引用

新稿在日期后写入 `![录音](./audio.wav)`，录音的历史版本位于 history 子目录，引用会调整为 `![录音](../audio.wav)`。阅读时显示顶部波形卡片，源码中可以修改或删除链接。删除链接不会删除音频。无引用的旧录音继续读取同目录的音频。

普通 Markdown 也能使用独占一行的音频图片式引用。每条音频引用对应一张卡片，超过两张时可以滚动查看，支持笔记库内的相对路径、绝对路径和本地 file URL。导出 Markdown 会按导出位置调整相对路径，音频留在原目录。[实窗示例](docs/V0.9.0/README.md)

## 编辑和版本历史

点击「复制」获取整篇 Markdown。点击正文即可在光标处修改，用 ⌘Z 撤销。点击正文外的空白、切篇、打开设置、开始录音、切出应用或关闭窗口都会自动保存，也可按 ⌘S。操作格式栏、篇内查找与替换时保留编辑状态。只有改过内容才会生成新版本。写入失败时保留草稿，可以重试或复制。「历史」可预览旧稿，恢复时另存一版。

CLI 的 read 默认读取最新编辑稿，其次是校对稿和原稿。--raw 始终读取原始转录。

## 构建

当前 Homebrew 的 whisper.cpp 动态库要求 macOS 26 或更高版本。构建需要 Swift 5.10 或更高版本和 Node.js 24（含 npm）。第一次构建侧栏需要下载锁定的依赖或已有 npm 缓存。侧栏运行时无需 Node.js 或网络。双击仓库根目录的 `SoundCanvas.command` 或执行 `make deploy` 在本机发布，详见[本机 CD](docs/Local-CD.md)。首次安装会在可用时创建 ~/.local/bin/soundcanvas，升级保留现有 CLI 选项。运行 `./script/build_and_run.sh` 可预览开发版本，原有 `--install` 已接入同一发布流程。

Whisper 实时字幕和整段重转录使用 Homebrew 的 libwhisper 和 ggml 动态库。默认模型在 ~/.cache/whisper-cpp/ggml-large-v3-turbo.bin。构建脚本通过 script/prepare_vad.sh 下载并校验 Silero v6.2.0 人声检测模型，默认缓存到同一目录。SOUNDCANVAS_VAD 可指定该模型的位置。可用 SOUNDCANVAS_MODEL 指定模型路径，SOUNDCANVAS_DIR 指定日记目录，SOUNDCANVAS_CODEX 指定 Codex CLI 路径。校对需要已配置的 Codex CLI。

## 质量门禁

默认用 `./script/quality_gate.sh --plan` 预览检查范围，再运行 `./script/quality_gate.sh`。规则见 [项目协议](AGENTS.md)。按改动选择相关测试组，文档调整不构建应用，界面调整不准备模型。需要完整桌面回归时使用 `./script/quality_gate.sh --full`。

涉及音频回放或 CLI 时，脚本通过 macOS 的 Samantha 和 Tingting 生成中英样本，加入四秒低电平尾音，在独立临时目录测试。需要本地模型、Python 3.9 或更高版本及上述系统语音。

门禁检查Whisper 回放在 3.5 秒内显示首条临时字幕、录音中至少三次更新、两次暂停续录、WAV 帧数一致、逐次字幕没有中英文反复切换及虚构推广语。另检查静音、前缀确认、回看跟随、尾句收尾、缺帧回退、重转录历史、录音锁、失败重试和原稿读取。Apple 真实回放仅在系统支持并装有相应语音资源时执行，缺少资源时跳过，测试不会主动下载。任何检查失败都会返回非零状态。

本地合并通过 `.githooks/pre-merge-commit` 运行同一脚本。新克隆可运行 `git config --local core.hooksPath .githooks` 启用。GitHub PR 工作流在 `.github/workflows/quality.yml` 中。测试录音只使用合成语音。

## 参考实现

- [Handy 的人声检测](https://github.com/cjpais/Handy/blob/main/src-tauri/src/audio_toolkit/vad/smoothed.rs) 使用前置缓冲和延迟结束，减少短句被截断。
- [WhisperStreaming 的 LocalAgreement](https://github.com/ufal/whisper_streaming/blob/main/whisper_online.py) 比对两次识别的最长共同前缀。这里按字符比较，兼容中文。
- [whisper.cpp](https://github.com/ggml-org/whisper.cpp/blob/v1.8.7/include/whisper.h) 提供流式 Silero 检测接口。音频保存完整，静音过滤只作用于识别输入。
