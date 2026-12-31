# Soundink

[English](README.md) · [中文审阅稿](README.zh-CN.md)

Soundink is a local-first macOS app for recording thoughts, watching live transcripts and working with Markdown notes. It combines a SwiftUI desktop shell, a structured Markdown editor, local speech recognition and an optional local proofreading model.

The desktop application is currently **V0.21.3, build 80**. The build targets Apple silicon Macs running macOS 26 or later.

## Features

| Area | Available behavior |
| --- | --- |
| Recording and live captions | Record while captions appear, pause and resume a take, then save the transcript. Whisper handles Chinese and English. Optional Apple Chinese and English engines use installed system speech resources. |
| Audio cards | Show a waveform, recording controls, playback progress and duration above the note. Each recording is saved as a WAV attachment referenced by Markdown. A note can contain multiple recordings. |
| Markdown editing | Click the body to edit, save automatically when leaving the editor or switching notes, and browse or restore saved revisions. Use the formatting toolbar, source view, tables, task lists, links, inline code, code blocks, images and the original Scratch formatting and font system. See [editor integration and save boundaries](docs/Reference-Editor.en.md). |
| Diagrams | Preview fenced Mermaid diagrams using the bundled offline engine. Switch between diagram source and preview, with inline syntax feedback. |
| Note library | Browse a collapsible folder tree, drag notes into folders, rename, pin, copy paths and move items to Trash. Sort notes by creation time, modification time or filename in either direction, with pinned items first. Recent files are ordered by their last opening time. |
| Find and presentation | Search the library, find or replace within a note, adjust typography and content width, switch interface language, and keep the app window on top. |
| Local proofreading | Use Qwen3-ASR-Refiner-0.6B with a personal glossary. Review suggested corrections before applying them, keep correction records and restore earlier note revisions. |
| Agent access | Read the note list as JSON and retrieve Markdown through the existing `soundcanvas` CLI. |

Whisper loads when a recording needs it. Pausing retains the recognition session for resuming. After completion, adaptive idle release returns the model memory. Heavy manuscript hosts are reclaimed when leaving long notes or diagrams. Memory measurements and their test conditions are documented in the model lifecycle record. [Model lifecycle](docs/Model-Lifecycle.en.md)

## Build and run

### Requirements

- Apple silicon, macOS 26 or later and an Xcode toolchain with the macOS 26 SDK.
- Homebrew in `/opt/homebrew`. The current Swift package links against its Whisper and ggml libraries. The recognition bridge has been tested with whisper.cpp 1.8.7.
- Node.js 24 with npm, Python 3.9 or later, and Git.
- A local Whisper model. The default is `ggml-large-v3-turbo.bin`, approximately 1.6 GB.

Install the command-line dependencies and clone the repository.

```sh
brew install whisper-cpp node@24 python
export PATH="$(brew --prefix node@24)/bin:$PATH"
git clone https://github.com/lang2021/Soundink.git
cd Soundink
```

Download the Whisper model and place it at the default location below. The speech model is managed separately from the source checkout. [Whisper model download](https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo.bin)

```text
~/.cache/whisper-cpp/ggml-large-v3-turbo.bin
```

Start a desktop development preview.

```sh
./script/build_and_run.sh
```

The script prepares and verifies the Silero VAD model, builds the web resources and Swift application, signs a preview bundle and opens it. The terminal stays attached until the preview closes. The first build can download dependencies and the VAD model. macOS requests microphone access when recording starts.

### Package and install locally

Use these commands from the primary checkout on main.

```sh
make package
make deploy
make status
```

Local deployment installs `~/Applications/Soundink.app`, maintains one current archive at `dist/releases/current/Soundink.zip` and keeps a rollback point. `make rollback` restores the previous application. Packages use ad hoc signing and depend on the installed Homebrew libraries on the destination Mac. [Local deployment guide](docs/Local-CD.en.md)

## First recording

1. Open Settings and choose a notes folder. Choose the desired transcription engine in the integration settings.
2. Start recording and choose either a new note or an append to the current note.
3. Wait for the listening state, then speak. Watch the waveform and live captions while recording.
4. Pause when needed and resume the same take. While paused, the sidebar can switch to other notes and return to the recording.
5. Finish the recording. Open the saved note, play its audio, edit the body or review its history. Quitting during a take asks whether to finish recording and quit or cancel.

## Optional local proofreading

The desktop Local Review action uses Qwen3-ASR-Refiner-0.6B through MLX. Setup requires `uv` and the `hf` command. Run the installer to fetch the pinned model revision and prepare its Python 3.12 runtime.

```sh
./script/install_refiner.sh
```

The installer also accepts an existing model snapshot directory as its first argument. The model and runtime are stored under `~/Library/Application Support/Soundink/Refiner`.

Manage preferred terms, aliases and context rules in Settings → Personal glossary. Select text and use the custom context menu to add a term. Local review presents passage-level suggestions, checks protected terms and other invariants, and saves accepted changes as a note revision. Meaning and recognition accuracy still require human review. [Local proofreading and glossary](docs/Local-Proofreading.en.md)

## Files and data

The selected notes folder contains Markdown files and recording directories. The default notes folder is `~/Library/Application Support/SoundCanvas/Diaries`. A recording directory contains `audio.wav`, its `started` timestamp and `original.md`, with further files created for revisions or CLI corrections.

An audio card is backed by an ordinary Markdown attachment reference.

```markdown
![录音](./audio.wav)
```

Audio, transcripts, note revisions and glossary data are stored locally. Whisper recognition, downloaded Apple speech resources and desktop Local Review perform their processing on the Mac. The optional `soundcanvas correct` command sends note text through the configured Codex CLI provider. Dependency and model installation can require network access.

## CLI for agents and scripts

First installation creates `~/.local/bin/soundcanvas` when that entry is available. The command name is `soundcanvas`. Replace `<id>` below with an ID returned by `list`.

```sh
soundcanvas history-migrate
soundcanvas list
soundcanvas read <id>
soundcanvas read <id> --raw
soundcanvas transcribe <id>
soundcanvas correct <id>
```

`list` prints a JSON array. `read` prints the current Markdown, while `--raw` reads the original transcript. `transcribe` processes an eligible audio entry. `correct` invokes the configured Codex CLI and writes a corrected manuscript. Writing commands print the resulting path on success and return a nonzero exit status on failure.

Development and CLI environments support `SOUNDCANVAS_DIR` for the notes directory, `SOUNDCANVAS_MODEL` for Whisper, `SOUNDCANVAS_VAD` for VAD and `SOUNDCANVAS_CODEX` for the Codex executable.

## Architecture and development

| Location | Responsibility |
| --- | --- |
| [Sources/SoundCanvas](Sources/SoundCanvas) | SwiftUI and AppKit window behavior, audio capture, recognition sessions, note storage, revisions, CLI and WebKit bridges. |
| [Sources/WhisperBridge](Sources/WhisperBridge) | C bridge to the installed whisper.cpp and ggml libraries. |
| [Sidebar](Sidebar) | React, TypeScript and TipTap resources for the note library, editor and settings, bundled for offline use. |
| [Refiner](Refiner) | Local MLX proofreading helper and pinned Python dependencies. |
| [Tests](Tests) | Swift, WebKit, synthetic-audio, CLI, proofreading and deployment regressions. |
| [script](script) | Scoped quality checks, frontend builds, model preparation and local packaging/deployment. |

When developing a change, preview and run its affected checks through the shared local entry point.

```sh
./script/quality_gate.sh --plan
./script/quality_gate.sh
```

Check selection follows the changed files. Audio checks use synthetic speech and an isolated notes directory. Documentation-only changes use the documentation gate. The development protocol defines the required checks and local merge workflow. [Development protocol](AGENTS.en.md)

Desktop web resources and their npm dependencies are maintained in `Sidebar/` and built through `script/build_sidebar.sh`. Earlier implementation plans and UI acceptance snapshots are available in the versioned repository history. [Historical snapshot](https://github.com/lang2021/Soundink/tree/V0.18.7)

## Documentation and license

- [Chinese README](README.zh-CN.md)
- [UI reuse and frontend maintenance](Sidebar/README.md)
- [Local deployment and rollback](docs/Local-CD.en.md)
- [Local proofreading and personal glossary](docs/Local-Proofreading.en.md)
- [Mermaid diagrams](docs/Mermaid.en.md)
- [Model lifecycle and memory measurements](docs/Model-Lifecycle.en.md)
- [Changelog](CHANGELOG.en.md)

Soundink is licensed under MIT. Reused Scratch UI components and icon sources carry their own attribution and license notices. [Project license](LICENSE) · [Scratch component license](Sidebar/LICENSE) · [Icon notices](Sidebar/src/components/icons/LICENSE)

Version history is stored in a local Git repository under `~/Library/Application Support/SoundCanvas/History`; automatic saving and the History/Restore controls remain available. Existing snapshots migrate with byte verification. Include this directory in backups. [Storage and migration](docs/History-Storage.en.md)

Per-library Git controls, manual text commits and individual-note restore are described in [Local folder versions](docs/Folder-Versions.en.md). Automatic note history remains independent.
