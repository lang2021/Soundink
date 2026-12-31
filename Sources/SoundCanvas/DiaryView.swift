import SwiftUI

struct DiaryView: View {
    @AppStorage("useTipTap") private var useTipTap = true
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    @ObservedObject var recorder: Recorder
    @Binding private var windowPinned: Bool
    @ObservedObject private var find: PageSearch
    @ObservedObject private var reading: ReadingPreferences
    @ObservedObject private var editor: JournalEditor
    @AppStorage("subtitleEngine") private var choice = SubtitleEngine.whisper
    @AppStorage("paperTheme") private var theme = PaperTheme.system
    @AppStorage("sidebarWidth") private var storedWidth = 256.0
    @AppStorage("sidebarHidden") private var hidden = false
    @Environment(\.colorScheme) private var scheme
    @StateObject private var versions = FolderVersionModel()
    @State private var focused = false
    @State private var palette = false
    @State private var proofSheet: ProofReview?
    @State private var sheet: DocumentSheet?
    @State private var discard = false
    @State private var copied = false
    @State private var settingsOpen = false
    @State private var settingsTab = 0
    @State private var fallbackID: String?
    @State private var toolbarFailed = false
    @State private var liveWidth: CGFloat?
    @State private var focusBody: String?
    @State private var focusNewBody = false
    private enum Naming {
        case create(String)
        case rename(LibraryTarget)
    }
    @State private var naming: Naming?

    private var canOpenFiles: Bool {
        recorder.canBrowse && !modal && !discard && editor.saveError == nil
    }

    private func openPendingFiles() {
        guard canOpenFiles, recorder.openPendingMarkdown() else { return }
        sheet = nil
        settingsOpen = false
        hidden = false
        focusBody = nil
        focusNewBody = false
    }

    init(recorder: Recorder, windowPinned: Binding<Bool>) {
        _windowPinned = windowPinned
        self.recorder = recorder
        reading = recorder.reading
        editor = recorder.editor
        find = recorder.find
    }

    private var ink: Ink { Ink(dark: (theme.scheme ?? scheme) == .dark, colors: reading.colors) }
    private var idle: Bool { recorder.pageState == .idle }
    private var recording: Bool { recorder.pageState == .recording || recorder.pageState == .paused }
    private var active: Bool { recording || recorder.state == .transcribing }

    @ViewBuilder private func card(_ attachment: JournalEditor.Attachment, number: Int? = nil) -> some View {
        switch attachment {
        case .available(let url):
            AudioPanel(recorder: recorder, audio: url, status: status, ink: ink, number: number)
        case .unavailable:
            Label(ui("找不到录音，请检查 Markdown 引用是否指向当前笔记文件夹内的音频。", "Recording unavailable. Check that the link points to audio in this folder."), systemImage: "speaker.slash")
                .foregroundStyle(ink.secondary).font(.callout).padding(.top, 12)
        case .none: EmptyView()
        }
    }

    @ViewBuilder private var cards: some View {
        if let entry = recorder.selected,
           recording || (recorder.state == .transcribing && !recorder.retranscribing) || (idle && entry.status == "audio") {
            card(.available(entry.audio))
        } else if !idle {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(status).foregroundStyle(ink.secondary)
                Spacer()
            }.padding(.top, 24)
        } else if editor.attachments.count > 1 {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(editor.attachments.indices, id: \.self) { index in
                        card(editor.attachments[index], number: index + 1)
                            .frame(minHeight: 90)
                    }
                }
                .slimScrollContent()
            }
            .frame(height: 184)
            .id(recorder.selected?.original)
        } else {
            card(editor.attachment)
        }
    }

    private var modal: Bool { recorder.quitPhase == .confirm || recorder.prompt != nil || recorder.removal != nil || naming != nil }

    private var workspace: some View {
        GeometryReader { proxy in
            let limit = max(194, min(460, proxy.size.width - 474))
            let width = min(limit, max(194, storedWidth))
            let sidebar = hidden || focused ? 0 : width
            let paneWidth = min(380.0, max(280.0, (proxy.size.width - sidebar) * 0.38))
            let versionsVisible = versions.showing && versions.info.enabled && versions.info.root == FolderVersions.canonical(Entry.root).path && !focused
            let docked = versionsVisible && proxy.size.width - sidebar - paneWidth >= 474
            HStack(spacing: 0) {
                if !hidden && !focused {
                    LibrarySidebar(library: recorder.library, versions: versions, generation: recorder.generation,
                                   enter: enter, copyPath: copyPath,
                                   canTrash: recorder.canTrash, trash: recorder.requestRemoval,
                                   rename: { id, folder in
                                       if let target = recorder.prepareRename(id, folder: folder) { naming = .rename(target) }
                                   },
                                   copyFolder: copyFolder, canTrashFolder: recorder.canTrashFolder,
                                   trashFolder: recorder.requestFolderRemoval,
                                   allEntries: recorder.entries, selected: recorder.selected?.id,
                                   active: active ? status : nil, locked: !recorder.canBrowse,
                                   pausedID: recorder.state == .paused ? recorder.recordingEntry?.id : nil, ink: ink,
                                   settings: { perform(.settings) }, select: recorder.select,
                                   newNote: { perform(.newNote) }, newFolder: { perform(.newFolder) },
                                   move: recorder.moveNote, duplicate: recorder.duplicate,
                                   batchMove: recorder.batchMove, liftFolder: recorder.liftFolder)
                        .frame(width: width - 6)
                    // Keep the grip outside both WebKit's tracking area and
                    // the text view's I-beam rectangle, including the scrollbar.
                    SidebarSplit(ink: ink, width: width, limit: limit, storedWidth: $storedWidth)
                        .background { HStack(spacing: 0) { ink.sidebar; ink.paper } }
                }
                VStack(spacing: 0) {
                    topBar(compact: proxy.size.width - (hidden || focused ? 85 : width) - (docked ? paneWidth : 0) < 620)
                    if !showsRichNote, !focused, idle, let entry = recorder.selected, editor.page != nil, !editor.raw, !editor.sourceMode {
                        if toolbarFailed {
                            Text(ui("格式栏加载失败，仍可编辑 Markdown", "Formatting unavailable. You can still edit Markdown.")).font(.caption).foregroundStyle(ink.secondary)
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
                            Text(ui("未能保存。", "Save failed. ") + failure).foregroundStyle(.orange)
                            Spacer()
                            Button(ui("重试", "Retry")) { recorder.saveEdits() }
                            Button(ui("放弃修改", "Discard changes")) { discard = true }
                        }
                        .padding(.horizontal, 20).padding(.vertical, 8)
                    } else if idle && recorder.changedExternally {
                        HStack {
                            Text(editor.dirty ? ui("磁盘上的稿件已更新。请先复制草稿。", "Note changed on disk. Copy your draft first.") : ui("磁盘上的稿件已更新。", "Note changed on disk."))
                            Spacer()
                            Button(ui("重新载入", "Reload")) { recorder.reload() }.disabled(editor.dirty)
                        }
                        .foregroundStyle(ink.secondary).padding(.horizontal, 20).padding(.vertical, 8)
                    }
                    cards.frame(maxWidth: reading.style.columnWidth).padding(.horizontal, ReadingStyle.gutter)
                    if idle { ProofStrip(recorder: recorder, presented: $proofSheet) }
                    if !recorder.message.isEmpty {
                        Text(recorder.message).textSelection(.enabled)
                            .foregroundStyle(.orange).padding(.horizontal, 20).padding(.top, 10)
                    }
                    if recorder.state == .recording && recorder.quiet {
                        Label(ui("已连续 10 秒没有声音，请检查麦克风。", "No sound for 10 seconds. Check your microphone."), systemImage: "mic.slash")
                            .foregroundStyle(.orange).padding(.top, 8)
                    }
                    // Leave the window resize edge outside the scrollbar's drag lane.
                    content.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.trailing, 4)
                }
                .frame(maxWidth: .infinity)
                .background(ink.paper)
                .overlay(alignment: .trailing) {
                    if versionsVisible && !docked {
                        versionPanel.frame(width: paneWidth).padding(.top, showsRichNote ? 82 : 44)
                    }
                }
                if docked { versionPanel.frame(width: paneWidth) }
            }
        }
        .opacity(settingsOpen ? 0 : 1)
        .allowsHitTesting(!settingsOpen)
        .accessibilityHidden(settingsOpen)
        .disabled(settingsOpen)
        .overlay {
            if settingsOpen {
                SettingsPage(choice: $choice, theme: $theme, reading: reading, recorder: recorder, versions: versions,
                             library: recorder.library, initialTab: settingsTab, ink: ink, back: { perform(.settings) })
            }
        }
        .blur(radius: modal ? 1.8 : 0)
        .disabled(recorder.quitPhase != .none || modal)
        .allowsHitTesting(recorder.quitPhase == .none && !modal)
        .accessibilityHidden(modal)
        .overlay {
            if recorder.quitPhase == .confirm, let entry = recorder.recordingEntry {
                QuitRecordingPrompt(recorder: recorder, entry: entry, ink: ink)
            } else if let naming, recorder.quitPhase == .none {
                switch naming {
                case .create(let parent):
                    NamePrompt(ink: ink, parent: parent, target: nil, cancel: { self.naming = nil }) { name in
                        let path = try NoteDirectory.create(name, under: parent)
                        recorder.library.browse(path)
                        self.naming = nil
                    }
                case .rename(let target):
                    NamePrompt(ink: ink, parent: (target.id as NSString).deletingLastPathComponent,
                               target: target, name: target.title, cancel: { self.naming = nil }) { name in
                        try recorder.rename(target, to: name)
                        self.naming = nil
                    }
                }
            } else if let removal = recorder.removal {
                RemovalPrompt(recorder: recorder, removal: removal, ink: ink)
            } else if let prompt = recorder.prompt, recorder.quitPhase == .none {
                RecordingPromptView(recorder: recorder, prompt: prompt, choice: choice, ink: ink)
            }
        }
    }

    private var versionPanel: some View {
        FolderVersionPanel(model: versions, ink: ink,
            flush: { recorder.canBrowse && recorder.saveEdits() },
            restored: { id in recorder.refresh(id) })
    }

    private var themedWorkspace: some View {
        workspace
        .onChange(of: recorder.quitPhase) {
            if recorder.quitPhase == .confirm {
                naming = nil
                sheet = nil
                NSApp.keyWindow?.makeFirstResponder(nil)
            }
            if recorder.quitPhase == .saving { settingsOpen = false }
        }
        .foregroundStyle(ink.text)
        .background(ink.paper)
        .modifier(InterfaceZoom(percent: reading.style.zoom))
        .overlay { ButtonHintLayer().allowsHitTesting(false).accessibilityHidden(true) }
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(theme.scheme)
    }

    var body: some View {
        themedWorkspace
        .task(id: Entry.root.path + ":" + String(recorder.generation) + ":" + String(versions.showing)) {
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            await versions.refresh(root: Entry.root, ignoring: NoteFolder.ignored)
        }
        .onChange(of: useTipTap) { fallbackID = nil }
        .onChange(of: recorder.selected?.id) {
            fallbackID = nil
            find.visibleParagraph = ""
            copied = false
            if recorder.pageState == .paused { recorder.library.close() }
        }
        .onChange(of: recorder.pendingURLs, initial: true) { openPendingFiles() }
        .onChange(of: canOpenFiles) { openPendingFiles() }
        .onReceive(recorder.actions, perform: perform)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            if idle && !discard { recorder.saveEdits() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            recorder.checkForUpdates()
        }
        .onReceive(NotificationCenter.default.publisher(for: .referenceWidthChanged)) { event in
            if let change = event.object as? ReferenceWidthChange { reading.setWidth(change.preset, points: change.points) }
        }
        .onChange(of: editor.raw) { copied = false; find.close(restore: false) }
        .onChange(of: editor.draft) {
            copied = false
            if editor.dirty { recorder.cancelProof() }
        }
        .task(id: editor.draft) {
            guard editor.dirty, let id = editor.document?.id else { return }
            do {
                try await Task.sleep(for: .milliseconds(editor.sourceMode ? 300 : 500))
                while find.rich?.composing == true || find.textView?.hasMarkedText() == true {
                    try await Task.sleep(for: .milliseconds(100))
                }
            } catch { return }
            guard !Task.isCancelled, editor.document?.id == id else { return }
            recorder.checkpoint()
        }
        .task(id: editor.document?.base.id) {
            guard let file = editor.document?.base.id else { return }
            var previous = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
                guard recorder.canBrowse, editor.document?.base.id == file else { continue }
                let current = try? URL(fileURLWithPath: file.path).resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                if previous?.contentModificationDate != current?.contentModificationDate ||
                   previous?.fileSize != current?.fileSize {
                    previous = current
                    recorder.checkForUpdates()
                }
            }
        }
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
        .sheet(isPresented: $palette) {
            CommandPalette(entries: recorder.entries, canEdit: editor.page != nil && !editor.raw) { action, id in
                palette = false
                DispatchQueue.main.async {
                    if let id { recorder.select(id) }
                    else if let action { perform(action) }
                }
            }
        }
        .sheet(item: $recorder.termEditor) { term in
            TermEditor(recorder: recorder, word: term)
        }
        .sheet(item: $proofSheet) { review in
            ProofSheet(recorder: recorder, review: review)
        }
        .sheet(item: $sheet) { document in
            RevisionSheet(document: document) {
                copied = false
                recorder.refresh(document.entry.id)
            }
            .preferredColorScheme(theme.scheme)
        }
        .alert(ui("放弃未保存的修改？", "Discard unsaved changes?"), isPresented: $discard) {
            Button(ui("继续编辑", "Continue editing"), role: .cancel) {}
            Button(ui("放弃修改", "Discard changes"), role: .destructive) { recorder.discardFailedEdits() }
        } message: {
            Text(ui("将重新载入磁盘上的稿件。", "The note will be reloaded from disk."))
        }
    }

    private func topBar(compact: Bool) -> some View {
        HStack(spacing: compact ? 2 : 5) {
            ToolButton(hidden ? ui("显示侧栏", "Show sidebar") : ui("隐藏侧栏", "Hide sidebar"), "sidebar.left") { hidden.toggle() }
                .keyboardShortcut("\\", modifiers: .command)
                .disabled(!recorder.canBrowse)
                .opacity(recorder.canBrowse ? 1 : 0.36)
            ViewThatFits(in: .horizontal) {
                Text((compact ? recorder.selected?.shortTime : recorder.selected?.started).map(ui.date) ?? ui("语音笔记", "Voice notes"))
                Text(recorder.selected?.shortTime.split(separator: " ").last.map(String.init) ?? ui("笔记", "Notes"))
                Color.clear.frame(width: 0, height: 1)
            }
            .help((recorder.selected?.started).map(ui.date) ?? ui("语音笔记", "Voice notes"))
            .font(.system(size: 13)).lineLimit(1)
            Spacer(minLength: 2)
            if hidden {
                ToolButton(ui("设置", "Settings"), "gearshape") { perform(.settings) }.disabled(!recorder.canBrowse)
            }
            Group {
                if let entry = recorder.selected {
                    if recorder.state == .paused, let paused = recorder.recordingEntry {
                        ToolButton(ui("返回暂停的录音", "Return to paused recording"), "pause.circle") {
                            recorder.library.close()
                            recorder.select(paused.id)
                        }
                    } else {
                        ToolButton(ui("开始录音", "Start recording"), "mic", action: start)
                    }
                    ink.line.frame(width: 1, height: 15).padding(.horizontal, 3)
                    if idle && entry.status == "audio" {
                        Button(ui("转录", "Transcribe")) { recorder.process(entry, correction: false) }.buttonStyle(.plain)
                            .disabled(recorder.state != .idle)
                            .buttonHint(recorder.state == .paused ? ui("请先结束暂停的录音", "Finish the paused recording first") : ui("转录", "Transcribe"))
                    } else if editor.document != nil || !idle {
                        ToolButton(ui("本地校对", "Local review"), "text.badge.checkmark") {
                            if let review = recorder.review { proofSheet = review }
                            else { recorder.proofreadLocally() }
                        }.disabled(editor.raw || recorder.state != .idle || recorder.proofJob != nil || recorder.changedExternally)
                        ToolButton(copied ? ui("已复制", "Copied") : ui("复制", "Copy"), copied ? "checkmark" : "doc.on.doc") {
                            if let snapshot = editor.snapshot { copy(snapshot) }
                        }
                        ToolButton(ui("历史", "History"), "clock.arrow.circlepath") {
                            guard recorder.saveEdits() else { return }
                            sheet = editor.document
                        }
                    }
                }
            }
            .opacity(idle ? 1 : 0.36)
            .disabled(!idle)
            .allowsHitTesting(idle)
            if let entry = recorder.selected, !idle || (entry.status != "audio" && editor.document != nil) {
                DocumentTools(windowPinned: $windowPinned, dark: ink.dark,
                              source: editor.sourceMode, finding: find.showing,
                              status: idle ? SaveStatus(editor, external: recorder.changedExternally) : .unavailable) { action in
                    guard recorder.selected?.id == entry.id, editor.document?.id == entry.id else { return }
                    perform(action)
                }
            } else {
                WindowPinButton(windowPinned: $windowPinned)
            }
        }
        .font(.system(size: 13)).foregroundStyle(ink.secondary).lineLimit(1)
        .padding(.leading, hidden ? 85 : 12).padding(.trailing, 16)
        .frame(height: 44)
        .background { Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture()) }
    }

    private var showsRichNote: Bool {
        guard let entry = recorder.selected, editor.page != nil else { return false }
        return useTipTap && !editor.raw && !editor.sourceMode && fallbackID != entry.id
    }

    @ViewBuilder private var content: some View {
        if active {
            SubtitleView(captions: recorder.captions, placeholder: placeholder, maxWidth: reading.style.columnWidth)
                .padding(.top, 24)
        } else if recorder.state == .requesting {
            Color.clear
        } else if let entry = recorder.selected {
            if editor.page != nil {
                Group {
                    if showsRichNote {
                        ManuscriptHost(editor: HybridEditor(referenceFocused: focused, editor: editor, find: find, entry: entry.id, dark: ink.dark,
                                     reading: reading.style, liveWidth: liveWidth,
                                     leave: { if !discard && editor.saveError == nil { recorder.saveEdits() } },
                                     back: { perform(.list) }, fallback: { fallbackID = entry.id },
                                     notes: recorder.entries, select: recorder.select, report: { recorder.message = $0 }, addTerm: recorder.addTerm))
                    } else {
                        ManuscriptView(editor: editor, find: find, back: { perform(.list) },
                                       ink: NSColor(ink.text), selectionColor: ink.override("selection").map(NSColor.init),
                                       reading: reading.style, liveWidth: liveWidth, addTerm: recorder.addTerm,
                                       leave: { if !discard && editor.saveError == nil { recorder.saveEdits() } })
                            .id(entry.original)
                    }
                }
                    .overlay {
                        if !showsRichNote && !editor.sourceMode {
                            ColumnHandles(reading: reading, liveWidth: $liveWidth, color: NSColor(ink.secondary))
                        }
                    }
                    .task(id: focusBody) {
                        guard !Task.isCancelled, focusBody == entry.id,
                              recorder.selected?.id == entry.id else { return }
                        if let rich = find.rich { rich.focus(body: focusNewBody) }
                        else if let text = find.textView as? ManuscriptTextView {
                            if focusNewBody { text.requestBodyFocus() }
                            else { text.requestFocus() }
                        }
                        focusNewBody = false
                        focusBody = nil
                    }
            } else {
                VStack(spacing: 14) {
                    Label(entry.status == "audio" ? ui("录音已保存，等待转录", "Recording saved, awaiting transcription") : ui("无法打开稿件", "Cannot open note"),
                          systemImage: "waveform").foregroundStyle(ink.secondary)
                    if idle && entry.status == "audio" {
                        Button(ui("直接写笔记", "Start writing")) {
                            do {
                                try entry.saveBlankNote()
                                recorder.message = ""
                                recorder.refresh(entry.id)
                                enter(entry.id)
                            } catch { recorder.message = error.localizedDescription }
                        }.buttonStyle(RecordingButtonStyle(ink: ink, primary: true))
                    }
                }
            }
        } else if idle {
            VStack(spacing: 16) {
                Image(systemName: "waveform").font(.system(size: 40, weight: .light))
                Text(ui("语音笔记", "Voice notes")).font(.system(size: 28, weight: .semibold))
                Text(ui("说出今天的想法，录音和文字都会保存在这台 Mac 上。", "Record your thoughts. Audio and notes stay on this Mac."))
                    .foregroundStyle(ink.secondary)
                Button(ui("开始第一篇录音", "Start your first recording"), systemImage: "mic", action: start)
                    .buttonStyle(.plain).padding(.horizontal, 14).padding(.vertical, 9)
                    .foregroundStyle(ink.paper).background(ink.text, in: RoundedRectangle(cornerRadius: 7))
            }
            .padding(.bottom, 68)
        }
    }

    private func start() {
        copied = false
        recorder.chooseRecordingDestination()
    }

    private func enter(_ id: String) {
        recorder.select(id)
        if recorder.selected?.id == id, editor.page != nil {
            editor.edit()
            focusNewBody = false
            focusBody = id
        }
    }

    private func perform(_ action: DiaryAction) {
        if action == .focus, active { focused.toggle(); return }
        guard !modal, recorder.canBrowse, sheet == nil, !discard, NSApp.keyWindow?.sheetParent == nil else { return }
        if case .zoom(let change) = action {
            let zoom = change == 0 ? 100 : min(150, max(70, reading.style.zoom + change))
            reading.change("zoom", value: String(zoom))
            return
        }
        if settingsOpen && action != .settings && action != .shortcuts { return }
        if !idle && ![DiaryAction.library, .settings, .shortcuts, .recent, .list, .newNote, .newFolder].contains(action) { return }
        switch action {
        case .palette:
            palette = true
        case .html:
            find.rich?.copyHTML()
        case .printNote:
            if let rich = find.rich { rich.printDocument() }
            else if let view = find.textView { view.printView(nil) }
        case .focus:
            focused.toggle()
        case .zoom: break
        case .shortcuts:
            guard recorder.saveEdits() else { return }
            settingsTab = 3
            settingsOpen = true
        case .newFolder:
            guard recorder.library.foldersEnabled, recorder.saveEdits() else { return }
            naming = .create(recorder.library.creationDirectory ?? NoteDirectory.parent(of: recorder.selected))
        case .newNote:
            if let id = recorder.newNote() {
                focusNewBody = true
                focusBody = id
            }
        case .newRecording:
            if recorder.state == .idle { start() }
        case .recent:
            hidden = false
            recorder.library.recentOnly.toggle()
        case .reload:
            if recorder.saveEdits() { recorder.reload() }
        case .format(let action):
            if let rich = find.rich { rich.format(action) }
            else if let text = find.textView { action.apply(to: text, editor: editor) }
        case .save:
            recorder.saveEdits()
        case .source:
            guard let id = editor.document?.id else { return }
            if !editor.sourceMode, let rich = find.rich, rich.usesReference {
                Task { @MainActor in
                    guard let anchor = await rich.visibleAnchor(), find.rich === rich,
                          editor.document?.id == id, !editor.sourceMode, recorder.saveEdits(),
                          editor.document?.id == id else { return }
                    find.close(restore: false)
                    find.visibleParagraph = anchor
                    editor.toggleSource()
                }
                return
            }
            guard recorder.saveEdits(), editor.document?.id == id else { return }
            find.close(restore: false)
            if editor.sourceMode, let text = find.textView, let layout = text.layoutManager,
               let container = text.textContainer {
                let position = layout.characterIndex(for: NSPoint(x: 1, y: text.visibleRect.minY),
                    in: container, fractionOfDistanceBetweenInsertionPoints: nil)
                let raw = text.string as NSString
                if position < raw.length {
                    let line = raw.substring(with: raw.lineRange(for: NSRange(location: position, length: 0)))
                    find.visibleParagraph = JournalOutput.plain(line).trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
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
            if focused { focused = false; return }
            guard recorder.saveEdits() else { return }
            hidden = false
            DispatchQueue.main.async { recorder.library.listFocus += 1 }
        case .find, .replace:
            guard editor.page != nil else { return }
            if action == .replace {
                guard !editor.raw else { recorder.message = ui("原稿只读，请返回当前稿再替换。", "The original is read-only. Return to the current version to replace text."); return }
                editor.edit()
            }
            find.open(replace: action == .replace)
        case .plain:
            if let snapshot = editor.snapshot { copy(JournalOutput.plain(snapshot)) }
        case .export:
            guard let snapshot = editor.snapshot, let started = recorder.selected?.started,
                  let document = editor.document, let window = find.rich?.web?.window ?? find.textView?.window else { return }
            let source = editor.raw ? document.entry.original : document.base.id
            JournalOutput.export(snapshot, from: source, started: started, window: window) { recorder.message = $0 }
        }
    }

    private func copyFolder(_ path: String) {
        do { copy(try NoteDirectory.folderURL(path).path) }
        catch { recorder.message = error.localizedDescription }
    }

    private func copyPath(_ entry: Entry) {
        let current = entry.id == recorder.selected?.id
        let file = current ? editor.visibleFile : entry.current
        guard let file, let saved = try? String(contentsOf: file, encoding: .utf8),
              !current || saved == editor.snapshot else {
            recorder.message = ui("当前内容与磁盘不一致，请先保存或重新载入后再复制路径。", "Save or reload the note before copying its path.")
            return
        }
        copy(file.path)
    }

    private func copy(_ content: String) {
        copied = JournalOutput.copy(content)
        if !copied { recorder.message = ui("复制失败", "Copy failed") }
        else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
        }
    }

    private var placeholder: String {
        if recorder.state == .transcribing { return "" }
        if recorder.state == .paused { return ui("已暂停", "Paused") }
        return recorder.interrupted ? ui("录音中，字幕暂不可用", "Recording. Live captions unavailable.") : ui("等待语音…", "Waiting for speech…")
    }

    private var status: String {
        switch recorder.state {
        case .idle: return ""
        case .requesting: return ui("正在准备录音…", "Preparing to record…")
        case .recording:
            if recorder.interrupted { return ui("录音中 · 字幕中断", "Recording · Captions interrupted") }
            if recorder.lagging { return ui("录音中 · 字幕追赶中", "Recording · Catching up") }
            return recorder.captions.isEmpty ? ui("正在听", "Listening") : ui("实时转录中", "Transcribing live")
        case .paused: return ui("已暂停", "Paused")
        case .transcribing: return recorder.retranscribing ? ui("正在重新转录…", "Transcribing again…") : ui("正在保存尾句…", "Saving final words…")
        case .correcting: return ui("正在校对…", "Proofreading…")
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

struct CommandPalette: View {
    let entries: [Entry]
    let canEdit: Bool
    let choose: (DiaryAction?, String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var cursor = 0
    @State private var notes: [(String, String)] = []
    static func results(notes: [(String, String)], canEdit: Bool, query: String) -> [(String, DiaryAction?, String?)] {
        var rows: [(String, DiaryAction?, String?)] = [("专注模式 · Focus", .focus, nil)]
        if canEdit {
            rows += [("导出 · Export", .export, nil), ("切换源码 · Source", .source, nil)]
        }
        rows += notes.map { ($0.0, nil, $0.1) }
        return rows.filter { query.isEmpty || $0.0.localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        let rows = Self.results(notes: notes, canEdit: canEdit, query: query)
        VStack(spacing: 10) {
            QueryField(hint: "搜索笔记或命令", value: $query, focus: 1, submit: { _ in
                guard rows.indices.contains(cursor) else { return }
                choose(rows[cursor].1, rows[cursor].2)
            }, escape: { dismiss() }, move: { delta in
                cursor = max(0, min(rows.count - 1, cursor + delta))
            }).frame(height: 30)
            Divider()
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(rows.indices, id: \.self) { i in
                            Button { choose(rows[i].1, rows[i].2) } label: {
                                Text(rows[i].0).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8).background(i == cursor ? Color.primary.opacity(0.09) : .clear)
                            }.buttonStyle(.plain).id(i)
                        }
                    }
                }.onChange(of: cursor) { reader.scrollTo(cursor) }
            }
        }.padding(16).frame(width: 460, height: 330)
            .onChange(of: query) { cursor = 0 }
            .task {
                notes = await Task.detached { entries.map { (JournalPreview.title(for: $0), $0.id) } }.value
            }
    }
}
