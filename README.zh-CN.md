# Soundink

[English 正式版](README.md) · [中文审阅稿](README.zh-CN.md)

Soundink 是一款本地优先的 macOS 录音与 Markdown 笔记应用，可以边说边看转录文字，并继续编辑、整理和回看笔记。应用结合 SwiftUI 桌面界面、结构化 Markdown 编辑器、本地语音识别和可选的本地校对模型。

当前桌面应用为 **V0.21.3，构建 80**。构建目标为运行 macOS 26 或更新系统的 Apple 芯片 Mac。

## 主要功能

| 功能 | 当前实现 |
| --- | --- |
| 录音与实时字幕 | 边录音边显示字幕，支持暂停、继续和结束保存。Whisper 支持中英文，可选 Apple 中文、英文引擎，使用已安装的系统语音资源。 |
| 音频卡片 | 在正文顶部显示声波、录音控制、播放进度和总时长。每次录音保存为 WAV，通过 Markdown 引用关联。一篇笔记可以包含多段录音。 |
| Markdown 编辑 | 点击正文直接编辑，离开编辑区域或切换笔记时自动保存，可浏览和恢复历史版本。支持格式栏、源码视图、表格、任务列表、链接、行内代码、代码块、图片，以及原版 Scratch 格式与字体系统。见[编辑器接入与保存边界](docs/Reference-Editor.md)。 |
| 流程图与图表 | 使用内置离线 Mermaid 引擎预览围栏代码块，支持图表源码与预览切换，并显示语法错误提示。 |
| 笔记管理 | 折叠文件夹树、拖动笔记到文件夹、重命名、置顶、复制路径和移到废纸篓。笔记可按创建时间、修改时间或文件名升降序排序，置顶优先。最近打开列表按最近打开时间排序。 |
| 查找与外观 | 全库搜索、篇内查找与替换、排版和正文宽度设置、中英文界面切换，以及窗口置顶。 |
| 本地校对 | Qwen3-ASR-Refiner-0.6B 配合个人术语库。应用修改前可审核建议，保留纠错记录，并通过笔记历史恢复旧稿。 |
| Agent 接口 | 沿用 `soundcanvas` CLI，以 JSON 读取笔记列表，并获取 Markdown 正文。 |

Whisper 在录音需要时加载，暂停期间保留识别会话以便继续。录音完成后根据空闲策略释放模型，离开长文或流程图笔记时回收重内容编辑宿主。内存实测与测试条件记录在模型生命周期文档中。[模型生命周期](docs/Model-Lifecycle.md)

## 构建与运行

### 环境要求

- Apple 芯片 Mac、macOS 26 或更新系统，以及包含 macOS 26 SDK 的 Xcode 工具链。
- 安装在 `/opt/homebrew` 的 Homebrew。当前 Swift 包链接其中的 Whisper 与 ggml 动态库，识别桥接已使用 whisper.cpp 1.8.7 验证。
- Node.js 24 与 npm、Python 3.9 或更新版本，以及 Git。
- 本地 Whisper 模型，默认使用约 1.6 GB 的 `ggml-large-v3-turbo.bin`。

安装命令行依赖并克隆仓库。

```sh
brew install whisper-cpp node@24 python
export PATH="$(brew --prefix node@24)/bin:$PATH"
git clone https://github.com/lang2021/Soundink.git
cd Soundink
```

下载 Whisper 模型，放到下面的默认路径。语音模型与源码目录分别管理。[Whisper 模型下载](https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo.bin)

```text
~/.cache/whisper-cpp/ggml-large-v3-turbo.bin
```

启动桌面开发预览。

```sh
./script/build_and_run.sh
```

脚本会准备并校验 Silero VAD 模型，构建前端资源和 Swift 应用，签名预览应用并打开。终端会持续等待预览窗口退出。首次构建可能需要下载依赖与 VAD 模型。开始录音时，macOS 会请求麦克风权限。

### 本地打包与安装

在主仓库的 main 分支执行。

```sh
make package
make deploy
make status
```

本机部署会安装到 `~/Applications/Soundink.app`，在 `dist/releases/current/Soundink.zip` 保留一份当前安装包，并保留回退点。`make rollback` 可恢复上一版应用。安装包使用临时签名，依赖目标 Mac 已安装的 Homebrew 动态库。[本机部署指南](docs/Local-CD.md)

## 第一次录音

1. 打开设置，选择笔记文件夹，并在集成设置中选择转录引擎。
2. 点击开始录音，选择新建笔记或追加到当前笔记。
3. 等待进入正在听的状态后说话，同时查看声波和实时字幕。
4. 需要思考时暂停，然后继续同一段录音。暂停时可以通过侧栏查看其他笔记，再回到录音。
5. 结束录音后打开保存的笔记，回放音频、修改正文或查看历史。录音期间退出应用，会询问结束录音并退出或取消。

## 可选的本地校对

桌面的本地校对通过 MLX 运行 Qwen3-ASR-Refiner-0.6B。安装需要 `uv` 和 `hf` 命令。执行安装脚本，下载固定版本的模型并准备 Python 3.12 运行环境。

```sh
./script/install_refiner.sh
```

也可以将已有模型快照目录作为脚本的第一个参数。模型和运行环境保存在 `~/Library/Application Support/Soundink/Refiner`。

在设置的个人术语库中管理标准写法、别名和上下文规则，选中文字后也可通过自定义右键菜单添加术语。本地校对逐段展示建议，检查受保护术语和其他约束，采纳后保存为新的笔记版本。语义和识别准确性仍需人工审核。[本地校对与个人术语库](docs/Local-Proofreading.md)

## 文件与数据

所选笔记文件夹中保存 Markdown 文件和录音子目录。默认笔记文件夹为 `~/Library/Application Support/SoundCanvas/Diaries`。一次录音目录中包含 `audio.wav`、记录开始时间的 `started`，以及 `original.md`。版本历史和 CLI 校对会按需生成其他文件。

音频卡片由普通的 Markdown 附件引用提供关联。

```markdown
![录音](./audio.wav)
```

音频、转录稿、笔记版本和术语库保存在本地。Whisper 识别、下载后的 Apple 语音资源和桌面本地校对都在 Mac 上处理。可选的 `soundcanvas correct` 命令会通过已配置的 Codex CLI 服务处理笔记文字。安装依赖与模型时可能需要联网。

## Agent 与脚本 CLI

首次本机安装会在入口可用时创建 `~/.local/bin/soundcanvas`，命令名为 `soundcanvas`。请将下面的 `<id>` 替换成 `list` 返回的笔记 ID。

```sh
soundcanvas history-migrate
soundcanvas list
soundcanvas read <id>
soundcanvas read <id> --raw
soundcanvas transcribe <id>
soundcanvas correct <id>
```

`list` 输出 JSON 数组。`read` 输出当前 Markdown，`--raw` 读取原始转录稿。`transcribe` 处理符合条件的录音条目。`correct` 调用已配置的 Codex CLI，写入校对稿。写入命令成功时输出结果路径，失败时返回非零退出码。

开发与 CLI 环境支持通过 `SOUNDCANVAS_DIR` 指定笔记目录、`SOUNDCANVAS_MODEL` 指定 Whisper 模型、`SOUNDCANVAS_VAD` 指定 VAD 模型、`SOUNDCANVAS_CODEX` 指定 Codex 可执行文件。

## 架构与开发

| 位置 | 职责 |
| --- | --- |
| [Sources/SoundCanvas](Sources/SoundCanvas) | SwiftUI 与 AppKit 窗口交互、音频采集、识别会话、笔记存储、历史、CLI 和 WebKit 桥接。 |
| [Sources/WhisperBridge](Sources/WhisperBridge) | 连接已安装 whisper.cpp 和 ggml 的 C 桥接层。 |
| [Sidebar](Sidebar) | 用于笔记列表、编辑器和设置页的 React、TypeScript 与 TipTap 资源，构建后离线加载。 |
| [Refiner](Refiner) | 本地 MLX 校对脚本与锁定的 Python 依赖。 |
| [Tests](Tests) | Swift、WebKit、合成音频、CLI、校对和部署回归。 |
| [script](script) | 按影响范围选择的质量检查、前端构建、模型准备和本机打包部署。 |

开发时使用共同的本地入口，预览并运行受本次改动影响的检查。

```sh
./script/quality_gate.sh --plan
./script/quality_gate.sh
```

检查范围根据变更文件选择。音频检查使用合成语音和隔离的笔记目录，纯文档变更使用文档门禁。开发协议定义必需检查和本地合并流程。[开发协议](AGENTS.en.md)

桌面前端资源和 npm 依赖统一在 `Sidebar/` 维护，通过 `script/build_sidebar.sh` 构建。早期实现计划和 UI 验收快照可在仓库的版本历史中查阅。[历史快照](https://github.com/lang2021/Soundink/tree/V0.18.7)

## 文档与许可

- [English README](README.md)
- [UI 复用与前端维护](Sidebar/README.zh-CN.md)
- [本机部署与回退](docs/Local-CD.md)
- [本地校对与个人术语库](docs/Local-Proofreading.md)
- [Mermaid 图表](docs/Mermaid.md)
- [模型生命周期与内存实测](docs/Model-Lifecycle.md)
- [版本记录](CHANGELOG.md)

Soundink 使用 MIT 许可，复用的 Scratch UI 组件和图标源码保留各自的署名与许可声明。[项目许可](LICENSE) · [Scratch 组件许可](Sidebar/LICENSE) · [图标声明](Sidebar/src/components/icons/LICENSE)

版本历史改存到 `~/Library/Application Support/SoundCanvas/History` 下的本地 Git 仓库，保留自动保存和历史／恢复操作，旧副本经过字节校验后迁移。备份时请包含该目录。[存储与迁移说明](docs/History-Storage.md)

每库 Git 开关、正文手动提交和逐篇恢复见[本地文件夹版本管理](docs/Folder-Versions.md)，原有笔记自动历史独立保留。
