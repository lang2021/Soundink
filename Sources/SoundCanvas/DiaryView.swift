import SwiftUI

struct DiaryView: View {
    @ObservedObject var recorder: Recorder
    @ObservedObject private var editor: JournalEditor
    @AppStorage("subtitleEngine") private var choice = SubtitleEngine.whisper
    @AppStorage("paperTheme") private var theme = PaperTheme.light
    @AppStorage("sidebarWidth") private var storedWidth = 256.0
    @AppStorage("sidebarHidden") private var hidden = false
    @Environment(\.colorScheme) private var scheme
    @State private var sheet: DocumentSheet?
    @State private var confirm = false
    @State private var copied = false

    init(recorder: Recorder) {
        self.recorder = recorder
        editor = recorder.editor
    }

    private var ink: Ink { Ink(dark: (theme.scheme ?? scheme) == .dark) }
    private var idle: Bool { recorder.state == .idle }
    private var recording: Bool { recorder.state == .recording || recorder.state == .paused }
    private var active: Bool { recording || recorder.state == .transcribing }

    var body: some View {
        GeometryReader { proxy in
            let limit = max(194, min(460, proxy.size.width - 474))
            let width = min(limit, max(194, storedWidth))
            HStack(spacing: 0) {
                if !hidden {
                    LibrarySidebar(entries: recorder.entries, selected: recorder.selected?.id,
                                   active: active ? status : nil, locked: !idle, ink: ink,
                                   theme: $theme, select: recorder.select, start: start,
                                   openDirectory: openDirectory)
                        .frame(width: width)
                }
                VStack(spacing: 0) {
                    topBar
                    tools
                    ink.rule
                    if recording {
                        Waveform(levels: recorder.levels, tint: ink.signal)
                            .frame(height: 84)
                            .padding(.horizontal, 28).padding(.vertical, 8)
                            .opacity(recorder.state == .paused ? 0.6 : 1)
                    }
                    if !recorder.message.isEmpty {
                        Text(recorder.message).textSelection(.enabled)
                            .foregroundStyle(.orange).padding(.horizontal, 20).padding(.top, 10)
                    }
                    if recorder.state == .recording && recorder.quiet {
                        Label("已连续 10 秒没有声音，请检查麦克风。", systemImage: "mic.slash")
                            .foregroundStyle(.orange).padding(.top, 8)
                    }
                    content.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity)
                .background(ink.paper)
            }
            .overlay(alignment: .leading) {
                if !hidden {
                    SidebarSplit(ink: ink, width: width, limit: limit, storedWidth: $storedWidth)
                        .offset(x: width - 4)
                }
            }
        }
        .foregroundStyle(ink.text)
        .background(ink.paper)
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(theme.scheme)
        .onChange(of: recorder.selected?.id) { copied = false }
        .onChange(of: editor.raw) { copied = false }
        .onChange(of: editor.editing) { copied = false }
        .sheet(item: $sheet) { document in
            RevisionSheet(document: document) {
                copied = false
                recorder.refresh(document.entry.id)
            }
            .preferredColorScheme(theme.scheme)
        }
        .alert("使用 Codex 校对这篇日记？", isPresented: $confirm) {
            Button("取消", role: .cancel) {}
            Button("发送正文并校对") {
                if let entry = recorder.selected { recorder.process(entry, correction: true) }
            }
        } message: {
            Text("Codex 会将文字发送至当前配置的模型服务。原稿会保留。")
        }
    }

    private var topBar: some View {
        HStack(spacing: 5) {
            ToolButton(hidden ? "显示侧栏" : "隐藏侧栏", "sidebar.left") { hidden.toggle() }
                .keyboardShortcut("\\", modifiers: .command)
            Text(recorder.selected?.started ?? "语音日记")
                .font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 2)
            if !idle {
                Text(status).foregroundStyle(recording ? ink.signal : ink.secondary)
                if recording {
                    Text(String(format: "%02d:%02d:%02d", recorder.elapsed / 3600,
                                recorder.elapsed / 60 % 60, recorder.elapsed % 60)).monospacedDigit()
                }
            } else if editor.editing {
                Text(editor.dirty ? "未保存" : "编辑中").font(.caption)
                ToolButton("复制", "doc.on.doc", action: copy)
                Button("取消") { editor.cancel(); recorder.message = "" }.buttonStyle(.plain)
                Button("保存") { recorder.saveEdits() }
                    .keyboardShortcut("s", modifiers: .command)
                    .buttonStyle(.plain).foregroundStyle(ink.text).fontWeight(.medium)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(ink.text.opacity(0.07), in: RoundedRectangle(cornerRadius: 5))
            } else if let document = editor.document {
                ToolButton(copied ? "已复制" : "复制", copied ? "checkmark" : "doc.on.doc", action: copy)
                ToolButton("编辑", "square.and.pencil", action: editor.edit).disabled(editor.raw)
                ToolButton("历史", "clock.arrow.circlepath") { sheet = document }
                Menu {
                    Button("用 Whisper 重新转录并另存一版") {
                        recorder.process(document.entry, correction: false)
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 24, height: 28)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help("更多操作").accessibilityLabel("更多操作")
            }
        }
        .font(.system(size: 13)).foregroundStyle(ink.secondary)
        .padding(.leading, hidden ? 85 : 12).padding(.trailing, 16)
        .frame(height: 44)
        .background { Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture()) }
    }

    private var tools: some View {
        HStack(spacing: 14) {
            if recording {
                Button(recorder.state == .paused ? "继续" : "暂停",
                       systemImage: recorder.state == .paused ? "play.fill" : "pause.fill") {
                    recorder.togglePause()
                }
                Button("结束录音", systemImage: "stop.circle") { recorder.finish() }
                Spacer()
                Text(recorder.activeEngine.rawValue).foregroundStyle(ink.secondary)
            } else if !idle {
                ProgressView().controlSize(.small)
                if active {
                    Text("录音已保存")
                }
                Spacer()
            } else if let entry = recorder.selected {
                Button("开始录音", systemImage: "mic", action: start)
                    .foregroundStyle(ink.text)
                ink.line.frame(width: 1, height: 15)
                engines
                Spacer(minLength: 0)
                Button("播放 / 停止", systemImage: "play.fill") { recorder.playback(entry) }
                    .labelStyle(.iconOnly).help("播放 / 停止")
                if !editor.editing {
                    if entry.status == "audio" {
                        Button("转录") { recorder.process(entry, correction: false) }
                    } else if entry.status == "transcribed" && !entry.hasEdits {
                        Button("AI 校对") { confirm = true }
                    } else {
                        Button(editor.raw ? "返回当前稿" : "查看原稿") {
                            do { try editor.open(entry, raw: !editor.raw) }
                            catch { recorder.message = error.localizedDescription }
                        }
                    }
                } else {
                    Text("切换时自动保存").font(.caption)
                }
            } else {
                Spacer()
            }
        }
        .buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(ink.secondary)
        .lineLimit(1).padding(.horizontal, 20).padding(.bottom, 5).frame(height: 36)
    }

    private var engines: some View {
        Menu {
            Picker("实时字幕", selection: $choice) {
                ForEach(SubtitleEngine.allCases, id: \.self) { Text($0.rawValue) }
            }
        } label: {
            HStack(spacing: 5) {
                Text(choice.rawValue)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(ink.secondary)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("实时字幕引擎").accessibilityValue(choice.rawValue)
        .help("实时字幕引擎 · 中英文混说建议使用 Whisper")
    }

    @ViewBuilder private var content: some View {
        if active {
            SubtitleView(captions: recorder.captions, placeholder: placeholder)
                .padding(.horizontal, 26).padding(.vertical, 12)
        } else if let entry = recorder.selected {
            if editor.page != nil {
                ManuscriptView(editor: editor, ink: NSColor(ink.text))
                    .id(entry.id)
                    .frame(maxWidth: 720)
                    .padding(.horizontal, 32)
            } else {
                Label(entry.status == "audio" ? "录音已保存，等待转录" : "无法打开稿件",
                      systemImage: "waveform").foregroundStyle(ink.secondary)
            }
        } else if idle {
            VStack(spacing: 16) {
                Image(systemName: "waveform").font(.system(size: 40, weight: .light))
                Text("语音日记").font(.system(size: 28, weight: .semibold))
                Text("说出今天的想法，录音和文字都会保存在这台 Mac 上。")
                    .foregroundStyle(ink.secondary)
                Button("开始第一篇录音", systemImage: "mic", action: start)
                    .buttonStyle(.plain).padding(.horizontal, 14).padding(.vertical, 9)
                    .foregroundStyle(ink.paper).background(ink.text, in: RoundedRectangle(cornerRadius: 7))
                engines.foregroundStyle(ink.secondary)
            }
            .padding(.bottom, 68)
        }
    }

    private func start() {
        copied = false
        recorder.start(using: choice)
    }

    private func openDirectory() {
        do {
            try FileManager.default.createDirectory(at: Entry.root, withIntermediateDirectories: true)
            if !NSWorkspace.shared.open(Entry.root) { throw Failure("打开日记文件夹失败") }
        } catch { recorder.message = error.localizedDescription }
    }

    private func copy() {
        guard let page = editor.page else { return }
        let content = editor.editing ? page.markdown(for: editor.draft) : page.original
        let clipboard = NSPasteboard.general
        clipboard.clearContents()
        copied = clipboard.setString(content, forType: .string)
        if !copied { recorder.message = "复制失败" }
    }

    private var placeholder: String {
        if recorder.state == .transcribing { return status }
        if recorder.state == .paused { return "已暂停" }
        return recorder.interrupted ? "录音中，字幕暂不可用" : "等待语音…"
    }

    private var status: String {
        switch recorder.state {
        case .idle: return ""
        case .requesting: return "正在准备录音…"
        case .recording:
            if recorder.interrupted { return "录音中 · 字幕中断" }
            if recorder.lagging { return "录音中 · 字幕追赶中" }
            return recorder.captions.isEmpty ? "正在听" : "实时转录中"
        case .paused: return "已暂停"
        case .transcribing: return recorder.retranscribing ? "正在重新转录…" : "正在保存尾句…"
        case .correcting: return "正在校对…"
        }
    }
}
