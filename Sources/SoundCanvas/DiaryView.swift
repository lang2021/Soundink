import SwiftUI

struct DiaryView: View {
    @ObservedObject var recorder: Recorder
    @ObservedObject private var find: PageSearch
    @ObservedObject private var reading: ReadingPreferences
    @ObservedObject private var editor: JournalEditor
    @AppStorage("subtitleEngine") private var choice = SubtitleEngine.whisper
    @AppStorage("paperTheme") private var theme = PaperTheme.light
    @AppStorage("sidebarWidth") private var storedWidth = 256.0
    @AppStorage("sidebarHidden") private var hidden = false
    @Environment(\.colorScheme) private var scheme
    @State private var sheet: DocumentSheet?
    @State private var discard = false
    @State private var copied = false
    @State private var settingsOpen = false
    @State private var settingsTab = 0
    @State private var toolbarFailed = false
    @State private var focusBody: String?

    init(recorder: Recorder) {
        self.recorder = recorder
        reading = recorder.reading
        editor = recorder.editor
        find = recorder.find
    }

    private var ink: Ink { Ink(dark: (theme.scheme ?? scheme) == .dark, colors: reading.colors) }
    private var idle: Bool { recorder.pageState == .idle }
    private var recording: Bool { recorder.pageState == .recording || recorder.pageState == .paused }
    private var active: Bool { recording || recorder.state == .transcribing }

    private var attachment: JournalEditor.Attachment {
        guard let entry = recorder.selected else { return .none }
        if recording || (recorder.state == .transcribing && !recorder.retranscribing) {
            return .available(entry.audio)
        }
        guard idle else { return .none }
        if entry.status == "audio" { return .available(entry.audio) }
        return editor.attachment
    }

    var body: some View {
        GeometryReader { proxy in
            let limit = max(194, min(460, proxy.size.width - 474))
            let width = min(limit, max(194, storedWidth))
            HStack(spacing: 0) {
                if !hidden {
                    LibrarySidebar(library: recorder.library, generation: recorder.generation,
                                   enter: enter, copyPath: copyPath, entries: recorder.entries, selected: recorder.selected?.id,
                                   active: active ? status : nil, locked: !recorder.canBrowse,
                                   pausedID: recorder.state == .paused ? recorder.recordingEntry?.id : nil, ink: ink,
                                   settings: { perform(.settings) }, select: recorder.select, start: start)
                        .frame(width: width)
                }
                VStack(spacing: 0) {
                    topBar(compact: proxy.size.width - (hidden ? 85 : width) < 620)
                    if idle, let entry = recorder.selected, editor.page != nil, !editor.raw, !editor.sourceMode {
                        if toolbarFailed {
                            Text("格式栏加载失败，仍可编辑 Markdown").font(.caption).foregroundStyle(ink.secondary)
                                .frame(height: 36)
                        } else {
                            TypographyWeb(dark: ink.dark, editor: editor, find: find,
                                          entry: entry.id, fallback: { toolbarFailed = true })
                                .frame(height: 36)
                        }
                    }
                    ink.rule
                    if idle && find.showing {
                        FindBar(find: find, ink: ink, canReplace: editor.editing)
                        ink.rule
                    }
                    if idle, let failure = editor.saveError {
                        HStack {
                            Text("未能保存。\(failure)").foregroundStyle(.orange)
                            Spacer()
                            Button("重试") { recorder.saveEdits() }
                            Button("放弃修改") { discard = true }
                        }
                        .padding(.horizontal, 20).padding(.vertical, 8)
                    } else if idle && recorder.changedExternally {
                        HStack {
                            Text(editor.dirty ? "磁盘上的稿件已更新。请先复制草稿。" : "磁盘上的稿件已更新。")
                            Spacer()
                            Button("重新载入") { recorder.reload() }.disabled(editor.dirty)
                        }
                        .foregroundStyle(ink.secondary).padding(.horizontal, 20).padding(.vertical, 8)
                    }
                    if case .available(let audio) = attachment {
                        AudioPanel(recorder: recorder, audio: audio, status: status, ink: ink)
                            .frame(maxWidth: reading.style.maxWidth)
                            .padding(.horizontal, 32)
                    } else if attachment == .unavailable {
                        Label("找不到录音，请检查 Markdown 引用是否指向当前笔记文件夹内的音频。", systemImage: "speaker.slash")
                            .foregroundStyle(ink.secondary).font(.callout).padding(.top, 12)
                    } else if !idle {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(status).foregroundStyle(ink.secondary)
                            Spacer()
                        }
                        .frame(maxWidth: reading.style.maxWidth)
                        .padding(.horizontal, 32).padding(.top, 24)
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
        .opacity(settingsOpen ? 0 : 1)
        .allowsHitTesting(!settingsOpen)
        .accessibilityHidden(settingsOpen)
        .disabled(settingsOpen)
        .overlay {
            if settingsOpen {
                SettingsPage(choice: $choice, theme: $theme, reading: reading, recorder: recorder,
                             initialTab: settingsTab, ink: ink, back: { perform(.settings) })
            }
        }
        .blur(radius: recorder.quitPhase == .confirm ? 1.8 : 0)
        .disabled(recorder.quitPhase != .none)
        .allowsHitTesting(recorder.quitPhase == .none)
        .accessibilityHidden(recorder.quitPhase == .confirm)
        .overlay {
            if recorder.quitPhase == .confirm, let entry = recorder.recordingEntry {
                QuitRecordingPrompt(recorder: recorder, entry: entry, ink: ink)
            }
        }
        .onChange(of: recorder.quitPhase) {
            if recorder.quitPhase == .confirm {
                sheet = nil
                NSApp.keyWindow?.makeFirstResponder(nil)
            }
            if recorder.quitPhase == .saving { settingsOpen = false }
        }
        .foregroundStyle(ink.text)
        .background(ink.paper)
        .modifier(InterfaceZoom(percent: reading.style.zoom))
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(theme.scheme)
        .onChange(of: recorder.selected?.id) {
            copied = false
            if recorder.pageState == .paused { recorder.library.close() }
        }
        .onReceive(recorder.actions, perform: perform)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            if idle && !discard { recorder.saveEdits() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            recorder.checkForUpdates()
        }
        .onChange(of: editor.raw) { copied = false; find.close(restore: false) }
        .onChange(of: editor.draft) { copied = false }
        .onChange(of: editor.editing) {
            copied = false
            if !editor.editing && find.replacing { find.close(restore: false) }
        }
        .onChange(of: recorder.state) {
            if recorder.state != .idle && recorder.state != .paused {
                settingsOpen = false
                find.close(restore: false)
                recorder.library.close()
            }
        }
        .sheet(item: $sheet) { document in
            RevisionSheet(document: document) {
                copied = false
                recorder.refresh(document.entry.id)
            }
            .preferredColorScheme(theme.scheme)
        }
        .alert("放弃未保存的修改？", isPresented: $discard) {
            Button("继续编辑", role: .cancel) {}
            Button("放弃修改", role: .destructive) { recorder.discardFailedEdits() }
        } message: {
            Text("将重新载入磁盘上的稿件。")
        }
    }

    private func topBar(compact: Bool) -> some View {
        HStack(spacing: compact ? 2 : 5) {
            ToolButton(hidden ? "显示侧栏" : "隐藏侧栏", "sidebar.left") { hidden.toggle() }
                .keyboardShortcut("\\", modifiers: .command)
                .opacity(recorder.canBrowse ? 1 : 0.36)
            ViewThatFits(in: .horizontal) {
                Text((compact ? recorder.selected?.shortTime : recorder.selected?.started) ?? "语音笔记")
                Text(recorder.selected?.shortTime.split(separator: " ").last.map(String.init) ?? "笔记")
                Color.clear.frame(width: 0, height: 1)
            }
            .help(recorder.selected?.started ?? "语音笔记")
            .font(.system(size: 13)).lineLimit(1)
            Spacer(minLength: 2)
            if hidden { ToolButton("设置", "gearshape") { perform(.settings) } }
            Group {
                if let entry = recorder.selected {
                    if recorder.state == .paused, let paused = recorder.recordingEntry {
                        ToolButton("返回暂停的录音", "pause.circle") {
                            recorder.library.close()
                            recorder.select(paused.id)
                        }
                    } else {
                        ToolButton("开始录音", "mic", action: start)
                    }
                    ink.line.frame(width: 1, height: 15).padding(.horizontal, 3)
                    if idle && entry.status == "audio" {
                        Button("转录") { recorder.process(entry, correction: false) }.buttonStyle(.plain)
                            .disabled(recorder.state != .idle)
                            .help(recorder.state == .paused ? "请先结束暂停的录音" : "转录")
                    } else if editor.document != nil || !idle {
                        ToolButton(copied ? "已复制" : "复制", copied ? "checkmark" : "doc.on.doc") {
                            if let snapshot = editor.snapshot { copy(snapshot) }
                        }
                        ToolButton("历史", "clock.arrow.circlepath") {
                            guard recorder.saveEdits() else { return }
                            sheet = editor.document
                        }
                        DocumentTools(library: recorder.library, entry: entry.id, dark: ink.dark,
                                      source: editor.sourceMode, finding: find.showing,
                                      status: idle ? SaveStatus(editor, external: recorder.changedExternally) : .unavailable) { action in
                            guard recorder.selected?.id == entry.id, editor.document?.id == entry.id else { return }
                            perform(action)
                        }
                    }
                }
            }
            .opacity(idle ? 1 : 0.36)
            .disabled(!idle)
            .allowsHitTesting(idle)
        }
        .disabled(!recorder.canBrowse)
        .font(.system(size: 13)).foregroundStyle(ink.secondary).lineLimit(1)
        .padding(.leading, hidden ? 85 : 12).padding(.trailing, 16)
        .frame(height: 44)
        .background { Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture()) }
    }

    @ViewBuilder private var content: some View {
        if active {
            SubtitleView(captions: recorder.captions, placeholder: placeholder)
                .frame(maxWidth: reading.style.maxWidth)
                .padding(.horizontal, 32).padding(.top, 24)
        } else if recorder.state == .requesting {
            Color.clear
        } else if let entry = recorder.selected {
            if editor.page != nil {
                ManuscriptView(editor: editor, find: find, back: { perform(.list) },
                               ink: NSColor(ink.text), selectionColor: ink.override("selection").map(NSColor.init), reading: reading.style,
                               leave: { if !discard && editor.saveError == nil { recorder.saveEdits() } })
                    .id(entry.original)
                    .task(id: focusBody) {
                        guard !Task.isCancelled, focusBody == entry.id,
                              recorder.selected?.id == entry.id else { return }
                        (find.textView as? ManuscriptTextView)?.requestFocus()
                        focusBody = nil
                    }
                    .frame(maxWidth: reading.style.maxWidth)
                    .padding(.horizontal, 32)
            } else {
                Label(entry.status == "audio" ? "录音已保存，等待转录" : "无法打开稿件",
                      systemImage: "waveform").foregroundStyle(ink.secondary)
            }
        } else if idle {
            VStack(spacing: 16) {
                Image(systemName: "waveform").font(.system(size: 40, weight: .light))
                Text("语音笔记").font(.system(size: 28, weight: .semibold))
                Text("说出今天的想法，录音和文字都会保存在这台 Mac 上。")
                    .foregroundStyle(ink.secondary)
                Button("开始第一篇录音", systemImage: "mic", action: start)
                    .buttonStyle(.plain).padding(.horizontal, 14).padding(.vertical, 9)
                    .foregroundStyle(ink.paper).background(ink.text, in: RoundedRectangle(cornerRadius: 7))
            }
            .padding(.bottom, 68)
        }
    }

    private func start() {
        copied = false
        recorder.start(using: choice)
    }

    private func enter(_ id: String) {
        recorder.select(id)
        if recorder.selected?.id == id, editor.page != nil {
            editor.edit()
            focusBody = id
        }
    }

    private func perform(_ action: DiaryAction) {
        guard recorder.canBrowse, sheet == nil, !discard, NSApp.keyWindow?.sheetParent == nil else { return }
        if case .zoom(let change) = action {
            let zoom = change == 0 ? 100 : min(150, max(70, reading.style.zoom + change))
            reading.change("zoom", value: String(zoom))
            return
        }
        if settingsOpen && action != .settings && action != .shortcuts { return }
        if !idle && ![DiaryAction.library, .settings, .shortcuts, .recent, .list].contains(action) { return }
        switch action {
        case .zoom: break
        case .shortcuts:
            guard recorder.saveEdits() else { return }
            settingsTab = 3
            settingsOpen = true
        case .newRecording:
            if recorder.state == .idle { start() }
        case .recent:
            hidden = false
            recorder.library.recentOnly.toggle()
        case .reload:
            if recorder.saveEdits() { recorder.reload() }
        case .format(let action):
            if let text = find.textView { action.apply(to: text, editor: editor) }
        case .save:
            recorder.saveEdits()
        case .pin:
            if let id = editor.document?.id { recorder.library.toggle(id) }
        case .source:
            guard let id = editor.document?.id, recorder.saveEdits(), editor.document?.id == id else { return }
            find.close(restore: false)
            editor.toggleSource()
        case .settings:
            guard recorder.saveEdits() else { return }
            if !settingsOpen { settingsTab = 0 }
            settingsOpen.toggle()
        case .library:
            guard recorder.saveEdits() else { return }
            hidden = false
            recorder.library.open()
        case .list:
            guard recorder.saveEdits() else { return }
            hidden = false
            DispatchQueue.main.async { recorder.library.listFocus += 1 }
        case .find, .replace:
            guard editor.page != nil else { return }
            if action == .replace {
                guard !editor.raw else { recorder.message = "原稿只读，请返回当前稿再替换。"; return }
                editor.edit()
            }
            find.open(replace: action == .replace)
        case .plain:
            if let snapshot = editor.snapshot { copy(JournalOutput.plain(snapshot)) }
        case .export:
            guard let snapshot = editor.snapshot, let started = recorder.selected?.started,
                  let document = editor.document, let window = find.textView?.window else { return }
            let source = editor.raw ? document.entry.original : document.base.id
            JournalOutput.export(snapshot, from: source, started: started, window: window) { recorder.message = $0 }
        }
    }

    private func copyPath(_ entry: Entry) {
        let current = entry.id == recorder.selected?.id
        let file = current ? editor.visibleFile : entry.current
        guard let file, let saved = try? String(contentsOf: file, encoding: .utf8),
              !current || saved == editor.snapshot else {
            recorder.message = "当前内容与磁盘不一致，请先保存或重新载入后再复制路径。"
            return
        }
        copy(file.path)
    }

    private func copy(_ content: String) {
        copied = JournalOutput.copy(content)
        if !copied { recorder.message = "复制失败" }
        else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
        }
    }

    private var placeholder: String {
        if recorder.state == .transcribing { return "" }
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

private struct InterfaceZoom: ViewModifier {
    let percent: Int
    func body(content: Content) -> some View {
        GeometryReader { frame in
            let scale = CGFloat(percent) / 100
            content.frame(width: frame.size.width / scale, height: frame.size.height / scale)
                .scaleEffect(scale, anchor: .topLeading)
        }.clipped()
    }
}
