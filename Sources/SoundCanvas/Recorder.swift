import AVFoundation
import AppKit
import Combine
import Darwin

protocol RecordingInput: AnyObject {
    func start() throws
    func pause()
    func disconnect()
}

extension AVAudioEngine: RecordingInput {
    func disconnect() {
        stop()
        inputNode.removeTap(onBus: 0)
    }
}

enum IdleModelBudget {
    static func retention(maximum: Duration, footprint: UInt64, pressured: Bool) -> Duration {
        if pressured { return .zero }
        return footprint > 250_000_000 ? min(maximum, .seconds(5)) : maximum
    }

    static var footprint: UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : 0
    }
}

@MainActor
final class Recorder: ObservableObject {
    enum State { case idle, requesting, recording, paused, transcribing, correcting }
    @Published var dictionary = PersonalDictionary()
    @Published var termEditor: PersonalTerm?
    @Published var review: ProofReview?
    @Published var proofJob: LocalProof?
    @Published var proofNotice = ""
    var dictionaryError: String?

    func addTerm(_ selection: String) {
        let text = selection.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 80, !text.contains(where: \.isNewline) else { return }
        if let existing = dictionary.words.first(where: {
            $0.term.localizedCaseInsensitiveCompare(text) == .orderedSame ||
            $0.aliases.contains(where: { $0.localizedCaseInsensitiveCompare(text) == .orderedSame })
        }) { termEditor = existing }
        else { termEditor = PersonalTerm(aliases: [text]) }
    }

    @Published var state = State.idle
    @Published var entries: [Entry] = []
    // The recorder owns its entry even when the editor is displaying a different one.
    @Published private(set) var recordingEntry: Entry?
    enum QuitPhase { case none, confirm, saving, approved }
    @Published private(set) var quitPhase = QuitPhase.none
    var canBrowse: Bool { quitPhase == .none && (state == .idle || state == .paused) }
    var pageState: State {
        state == .paused && selected?.id != recordingEntry?.id ? .idle : state
    }

    let editor = JournalEditor()
    let reading = ReadingPreferences()
    let actions = PassthroughSubject<DiaryAction, Never>()
    let library = LibrarySearch()
    weak var mainWindow: NSWindow?
    @Published var pendingURLs: [URL] = []
    var canAppend: Bool { editor.document?.entry.isExternal == false }
    let find = PageSearch()
    @Published private(set) var changedExternally = false
    @Published private(set) var generation = 0
    func markProofSaved() { generation += 1 }
    @Published private(set) var retranscribing = false
    @Published var selected: Entry? {
        didSet {
            cancelProof()
            changedExternally = false
            find.close(restore: false)
            do { try editor.open(selected) }
            catch { message = error.localizedDescription }
        }
    }
    @Published var message = ""
    @Published var elapsed = 0
    @Published var levels = [CGFloat](repeating: 0, count: 160)
    @Published var captions = Captions()
    @Published var quiet = false
    @Published var lagging = false
    @Published var interrupted = false
    @Published var activeEngine = SubtitleEngine.whisper
    private var meter = InputMeter()
    private var engine: RecordingInput?
    private var capture: AudioCapture?
    private var live: CaptionSession?
    private var loading: Task<WhisperModel, Error>?
    private var modelGeneration = 0
    private var recordingLock: FileHandle?
    private var appendTarget: DocumentSheet?
    enum RecordingPrompt { case destination, failedNew, failedAppend }
    @Published var prompt: RecordingPrompt?
    @Published private(set) var removal: LibraryTarget?
    private weak var activePlayer: RecordingPlayback?

    func togglePlayback(_ player: RecordingPlayback) {
        if activePlayer !== player { activePlayer?.pause() }
        activePlayer = player
        player.toggle()
    }

    private func stopPlayback() {
        activePlayer?.pause()
        activePlayer = nil
        playback.stop()
    }
    private var timer: Timer?
    let playback = RecordingPlayback()

    private let modelIdleDelay: Duration
    private var idleModelRelease: Task<Void, Never>?
    private var memoryPressured = false
    private let memoryPressureSource = DispatchSource.makeMemoryPressureSource(
        eventMask: [.normal, .warning, .critical], queue: .main)
    private let terminate: @MainActor () -> Void

    init(modelIdleDelay: Duration = .seconds(60), terminate: @escaping @MainActor () -> Void = { NSApp.terminate(nil) }) {
        do { dictionary = try PersonalDictionary.load() }
        catch { dictionaryError = error.localizedDescription }
        self.terminate = terminate
        self.modelIdleDelay = modelIdleDelay
        memoryPressureSource.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.memoryPressureChanged(!self.memoryPressureSource.data.contains(.normal))
            }
        }
        memoryPressureSource.resume()
        refresh(library.recentIDs.first)
        if let selected {
            library.recentOnly = selected.isExternal
            library.opened(selected.id)
        }
    }

    deinit { memoryPressureSource.cancel() }

    func memoryPressureChanged(_ pressured: Bool) {
        memoryPressured = pressured
        scheduleModelRelease()
    }

    var hasRecordingModel: Bool { loading != nil }

    // The same pending task owns both initialization and the reusable result.
    func recordingModel() async throws -> WhisperModel {
        idleModelRelease?.cancel()
        idleModelRelease = nil
        if loading == nil {
            modelGeneration += 1
            loading = Task.detached(priority: .userInitiated) { try WhisperModel() }
        }
        let pending = loading!, generation = modelGeneration
        do { return try await pending.value }
        catch {
            if generation == modelGeneration { loading = nil }
            throw error
        }
    }

    func scheduleModelRelease() {
        idleModelRelease?.cancel()
        idleModelRelease = nil
        guard loading != nil, state == .idle, live == nil, quitPhase == .none else { return }
        let delay = IdleModelBudget.retention(maximum: modelIdleDelay,
                                              footprint: IdleModelBudget.footprint, pressured: memoryPressured)
        idleModelRelease = Task { [weak self] in
            do { try await Task.sleep(for: delay) }
            catch { return }
            guard !Task.isCancelled, let self, self.state == .idle,
                  self.live == nil, self.quitPhase == .none else { return }
            self.loading = nil
            self.idleModelRelease = nil
            malloc_zone_pressure_relief(nil, 0)
        }
    }

    // Release the GPU context before ggml tears down its Metal device at exit.
    func unloadModel() async {
        cancelProof()
        idleModelRelease?.cancel()
        idleModelRelease = nil
        let pending = loading
        loading = nil
        _ = await pending?.result
    }

    private func libraryEntries() throws -> [Entry] {
        // Entry.list intentionally excludes the locked WAV from other processes.
        var folders = [String]()
        var items = try Entry.list(onFolder: { folders.append($0) })
        if library.folders != folders { library.folders = folders }
        if let recordingEntry, !items.contains(where: { $0.id == recordingEntry.id }) {
            items.insert(recordingEntry, at: 0)
        }
        return library.includingExternalNotes(items)
    }

    func refresh(_ id: String? = nil) {
        do {
            entries = try libraryEntries()
            selected = entries.first { $0.id == (id ?? selected?.id) } ?? entries.first
        } catch { message = error.localizedDescription }
    }

    func switchFolder(to root: URL, ignoring ignored: [String]) throws {
        guard state == .idle, quitPhase == .none, saveEdits() else {
            throw Failure("请先保存修改并结束录音。")
        }
        guard NoteFolder.override == nil else { throw Failure("文件夹由 SOUNDCANVAS_DIR 指定。") }
        let url = root.standardizedFileURL.resolvingSymlinksInPath()
        guard !Entry.isRecordingFolder(url) else {
            throw Failure("请选择这条录音所在的上级文件夹。")
        }
        var folders = [String]()
        let scanned = try Entry.list(in: url, ignoring: ignored, onFolder: { folders.append($0) })
        let same = url.path == Entry.root.standardizedFileURL.path
        let previous = same ? selected?.id : nil

        NoteFolder.defaults.set(url.path, forKey: "notesLocation")
        NoteFolder.defaults.set(ignored, forKey: "ignoredFolders")
        if !same { library.useFolder(url) }
        library.folders = folders
        let fresh = library.includingExternalNotes(scanned)
        let next = fresh.first { $0.id == previous }
        if next?.audio != selected?.audio { stopPlayback() }
        message = ""
        entries = fresh
        selected = next ?? fresh.first { $0.id == library.recentIDs.first } ?? fresh.first
        if let selected {
            if selected.isExternal { library.recentOnly = true }
            library.opened(selected.id)
        }
        generation += 1
    }

    func checkForUpdates() {
        guard canBrowse else { return }
        do {
            let fresh = try libraryEntries()
            if let selected {
                changedExternally = editor.changedOnDisk(fresh.first { $0.id == selected.id })
            } else {
                selected = fresh.first
            }
            entries = fresh
            generation += 1
        } catch { message = error.localizedDescription }
    }

    func reload() {
        guard pageState == .idle, !editor.dirty else { return }
        editor.cancel()
        message = ""
        refresh()
    }

    func discardFailedEdits() {
        guard editor.saveError != nil, pageState == .idle else { return }
        editor.cancel()
        reload()
    }

    func checkpoint() {
        guard canBrowse, editor.dirty, editor.saveError == nil, find.rich?.composing != true,
              find.textView?.hasMarkedText() != true else { return }
        do {
            try editor.save(keepEditing: true)
            if let document = editor.document {
                if appendTarget?.id == document.id { appendTarget = document }
                if let index = entries.firstIndex(where: { $0.id == document.id }) {
                    entries[index] = document.entry
                }
            }
            generation += 1
        } catch {
            editor.saveError = error.localizedDescription
            checkForUpdates()
        }
    }

    @discardableResult
    func saveEdits() -> Bool {
        guard find.rich?.composing != true else { return false }
        guard editor.editing else { return true }
        // Let AppKit finish any composition before snapshotting or switching entries.
        if let text = find.textView {
            if let window = text.window, window.firstResponder === text,
               !window.makeFirstResponder(nil) { return false }
            guard !text.hasMarkedText() else { return false }
        }
        do {
            let changed = editor.dirty || editor.hasCheckpoint
            try editor.save()
            message = ""
            if changed {
                let savedID = selected?.id
                refresh(savedID)
                if let target = appendTarget, target.id == savedID, editor.document?.id == savedID {
                    appendTarget = editor.document
                }
                generation += 1
            }
            return true
        } catch {
            editor.saveError = error.localizedDescription
            checkForUpdates()
            return false
        }
    }

    func canTrash(_ entry: Entry) -> Bool {
        canBrowse && !entry.isExternal && prompt == nil && entry.id != recordingEntry?.id && entry.id != appendTarget?.id
    }

    func duplicate(_ entry: Entry) {
        guard canBrowse, saveEdits() else { return }
        do {
            let id = try JournalOutput.duplicate(entry)
            refresh(id)
            library.opened(id)
            library.reveal(id)
        } catch { message = error.localizedDescription }
    }

    func batchMove(_ ids: [String], to folder: String) {
        guard canBrowse, saveEdits() else { return }
        var failed = [String]()
        for id in ids {
            guard let entry = entries.first(where: { $0.id == id }), canTrash(entry) else {
                failed.append(id)
                continue
            }
            if NoteDirectory.parent(of: entry) == folder { continue }
            moveNote(id, to: folder)
            if entries.contains(where: { $0.id == id }) { failed.append(id) }
        }
        message = failed.isEmpty ? "" : "未移动 " + failed.joined(separator: "、")
    }

    func liftFolder(_ id: String) {
        guard canTrashFolder(id), saveEdits() else { return }
        let parent = (id as NSString).deletingLastPathComponent
        guard !parent.isEmpty else { return }
        let grandparent = (parent as NSString).deletingLastPathComponent
        let name = (id as NSString).lastPathComponent
        let next = grandparent.isEmpty ? name : grandparent + "/" + name
        do {
            let folder = try FolderTarget(id)
            let destination = try NoteDirectory.resolve(grandparent, in: Entry.root).appending(path: name)
            try folder.perform { _ in try folder.relocate(to: destination) }
            library.renamed(id, to: next)
            let selectedID = selected?.id
            if let selectedID, selectedID.hasPrefix(id + "/") {
                refresh(next + selectedID.dropFirst(id.count))
            } else { refresh(selectedID) }
            generation += 1
        } catch { message = error.localizedDescription }
    }

    func moveNote(_ id: String, to folder: String) {
        guard removal == nil, library.browsing, folder.isEmpty || library.folders.contains(folder),
              let entry = entries.first(where: { $0.id == id }), canTrash(entry),
              NoteDirectory.parent(of: entry) != folder, saveEdits() else { return }
        do {
            let movingSelection = selected?.id == id
            let moved = try NoteTarget(entry).move(to: folder)
            library.moved(id, to: moved)
            message = ""
            entries = try libraryEntries()
            if movingSelection {
                stopPlayback()
                selected = entries.first { $0.id == moved }
            }
            generation += 1
        } catch {
            message = error.localizedDescription
            checkForUpdates()
        }
    }

    func prepareRename(_ id: String, folder: Bool) -> LibraryTarget? {
        guard removal == nil, canBrowse, saveEdits() else { return nil }
        do {
            if folder {
                guard canTrashFolder(id) else { return nil }
                return .folder(try FolderTarget(id))
            }
            guard let entry = entries.first(where: { $0.id == id }), canTrash(entry) else { return nil }
            return .note(try NoteTarget(entry))
        } catch {
            message = error.localizedDescription
            return nil
        }
    }

    func rename(_ target: LibraryTarget, to name: String) throws {
        let allowed: Bool
        switch target {
        case .note(let note): allowed = canTrash(note.entry)
        case .folder(let folder): allowed = canTrashFolder(folder.id)
        }
        guard allowed, removal == nil, !editor.dirty else {
            throw Failure(InterfaceLanguage.current("当前无法重命名，请稍后重试。", "Cannot rename right now. Please try again."))
        }
        let id = try target.rename(name)
        library.renamed(target.id, to: id)
        message = ""
        do {
            entries = try libraryEntries()
            if let current = selected, target.contains(current) {
                if target.id != id { stopPlayback() }
                let newID = id + current.id.dropFirst(target.id.count)
                selected = entries.first { $0.id == newID }
            }
            generation += 1
        } catch { message = error.localizedDescription }
    }

    func requestRemoval(_ entry: Entry) {
        guard removal == nil, canTrash(entry), saveEdits(),
              let fresh = entries.first(where: { $0.id == entry.id && $0.original.path == entry.original.path }) else { return }
        do { removal = .note(try NoteTarget(fresh)) }
        catch { message = error.localizedDescription }
    }

    func canTrashFolder(_ path: String) -> Bool {
        guard canBrowse, prompt == nil, library.browsing, !path.isEmpty, library.folders.contains(path) else { return false }
        let parent = Entry.root.appending(path: path).standardizedFileURL.pathComponents
        // Appended takes can have a private ID unrelated to their parent folder.
        return ![recordingEntry, appendTarget?.entry].compactMap { $0 }.contains {
            $0.original.standardizedFileURL.pathComponents.starts(with: parent)
        }
    }

    func requestFolderRemoval(_ path: String) {
        guard removal == nil, canTrashFolder(path), saveEdits() else { return }
        do { removal = .folder(try FolderTarget(path)) }
        catch { message = error.localizedDescription }
    }

    func cancelRemoval() { removal = nil }

    func confirmRemoval(using move: (URL) throws -> Void = {
        try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
    }) {
        guard let removal else { return }
        defer { cancelRemoval() }
        guard !editor.dirty else { return }
        let index = library.visible(entries).firstIndex(where: removal.contains)
        do {
            switch removal {
            case .note(let note):
                guard canTrash(note.entry) else { return }
                try note.perform { try GitHistory.removing($0, perform: move) }
                library.forget(note.entry.id)
            case .folder(let folder):
                guard canTrashFolder(folder.id) else { return }
                try folder.perform { try GitHistory.removing($0, perform: move) }
                library.forgetFolder(folder.id)
            }
            message = ""
            entries.removeAll(where: removal.contains)
            if let current = selected, removal.contains(current) {
                stopPlayback()
                let remaining = library.visible(entries)
                selected = remaining.isEmpty ? entries.first : remaining[min(index ?? 0, remaining.count - 1)]
                if let selected { library.opened(selected.id) }
            }
            generation += 1
        } catch { message = error.localizedDescription }
    }

    func openPendingMarkdown() -> Bool {
        // Keep Finder requests pending through recording and edit conflicts.
        guard !pendingURLs.isEmpty, canBrowse, prompt == nil, removal == nil, saveEdits() else { return false }
        let files = pendingURLs
        pendingURLs.removeAll()
        var opened = false
        for url in files {
            if openMarkdown(url) { opened = true }
        }
        return opened
    }

    private func openMarkdown(_ url: URL) -> Bool {
        do {
            let file = try Entry.openedMarkdown(url)
            // Validate the complete document before replacing the current selection.
            _ = try file.read()
            // Do not rescan the entire library on each Finder event. A file opened
            // outside it must also work when the configured volume is unavailable.
            var fresh = entries
            if file.original.pathComponents.starts(with: Entry.root.standardizedFileURL.pathComponents),
               !fresh.contains(where: { $0.original.path == file.original.path }) {
                fresh = (try? libraryEntries()) ?? fresh
            }
            let target: Entry
            fresh.removeAll { $0.id == file.id }
            if let index = fresh.firstIndex(where: { $0.status == "markdown" && $0.original.path == file.original.path }) {
                target = try Entry(markdown: file.original, relativeID: fresh[index].id)
                fresh[index] = target
                if library.recentIDs.contains(file.id) { library.forget(file.id) }
            } else {
                target = file
                fresh.append(target)
            }
            stopPlayback()
            message = ""
            library.close()
            library.searching = false
            library.recentOnly = true
            entries = fresh
            selected = target
            library.opened(target.id)
            generation += 1
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    func select(_ id: String) {
        guard canBrowse else { return }
        if !library.browsing { library.reveal(id) }
        if selected?.id == id { library.opened(id); return }
        guard saveEdits(),
              let target = entries.first(where: { $0.id == id }) else { return }
        stopPlayback()
        message = ""
        selected = target
        library.opened(target.id)
    }

    func readyToClose() -> Bool {
        guard state == .idle else {
            message = "请等待处理完成后再退出。"
            return false
        }
        return saveEdits()
    }

    func requestQuit() {
        cancelRemoval()
        guard quitPhase == .none else { return }
        if recordingEntry != nil {
            quitPhase = .confirm
        } else if readyToClose() {
            exitAfterSaving(nil)
        }
    }

    func cancelQuit() {
        if quitPhase == .confirm { quitPhase = .none }
    }

    func confirmQuit() {
        guard quitPhase == .confirm else { return }
        guard saveEdits(), let result = finishRecording() else {
            quitPhase = .none
            return
        }
        exitAfterSaving(result)
    }

    // Let AppKit return to its normal run loop while the last caption drains.
    // Only reissue termination once both the file and the model are closed.
    private func exitAfterSaving(_ result: Task<Bool, Never>?) {
        quitPhase = .saving
        Task {
            if let result, !(await result.value) {
                quitPhase = .none
                return
            }
            await unloadModel()
            quitPhase = .approved
            terminate()
        }
    }

    func chooseRecordingDestination() {
        guard quitPhase == .none, state == .idle, prompt == nil, saveEdits() else { return }
        activePlayer?.pause()
        prompt = .destination
    }

    func start(using choice: SubtitleEngine, append: Bool) {
        guard quitPhase == .none, state == .idle, prompt == .destination, saveEdits() else { return }
        let destination = append ? editor.document : nil
        guard !append || canAppend else { return }
        prompt = nil
        stopPlayback()
        let started = Date()
        let target = Entry.root
        cancelProof()
        idleModelRelease?.cancel()
        idleModelRelease = nil
        state = .requesting
        message = ""
        Task {
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                state = .idle
                scheduleModelRelease()
                message = InterfaceLanguage.current("请在系统设置 → 隐私与安全性 → 麦克风中允许 Soundink 录音。", "Allow Soundink to access the microphone in System Settings → Privacy & Security.")
                return
            }
            do {
                activeEngine = choice
                quiet = false
                lagging = false
                interrupted = false
                captions = Captions()
                meter = InputMeter()
                await startLive()
                let engine = AVAudioEngine()
                let node = engine.inputNode
                let format = node.outputFormat(forBus: 0)
                guard format.sampleRate > 0, format.channelCount > 0 else {
                    throw Failure("没有可用的麦克风")
                }
                guard target.path == Entry.root.path else { throw Failure("保存位置已更改，请重新开始录音。") }
                let entry = try destination.map { try Entry.createTake(at: started, for: $0.entry, in: target) }
                    ?? Entry.create(at: started, in: target)
                let capture = try AudioCapture(input: format, destination: entry.audio)
                let lock = try entry.lock(recording: true)
                node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                    capture.receive(buffer)
                }
                do { try engine.start() }
                catch {
                    engine.disconnect()
                    capture.close()
                    throw error
                }
                beginRecording(entry, capture: capture, lock: lock, engine: engine, session: live, appendingTo: destination)
            } catch {
                live?.stop()
                live = nil
                state = .idle
                scheduleModelRelease()
                message = error.localizedDescription
            }
        }
    }

    func beginRecording(_ entry: Entry, capture: AudioCapture, lock: FileHandle,
                        engine: RecordingInput, session: CaptionSession?, appendingTo destination: DocumentSheet? = nil) {
        idleModelRelease?.cancel()
        idleModelRelease = nil
        appendTarget = destination
        self.engine = engine
        self.capture = capture
        live = session
        recordingLock = lock
        recordingEntry = entry
        entries.insert(entry, at: 0)
        if destination == nil { library.opened(entry.id) }
        selected = entry
        elapsed = 0
        levels = Array(repeating: 0, count: 160)
        state = .recording
        startTimer()
    }

    private func startTimer() {
        timer = Timer.scheduledTimer(withTimeInterval: 1 / 40, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
    }

    private func startLive() async {
        let sink = CaptionSink(update: { [weak self] in self?.captions = $0 }, failure: { [weak self] error in
            self?.interrupted = true
            self?.message = error.localizedDescription + "，录音仍会保存，结束后将重新转录。"
        })
        if activeEngine != .whisper {
            do {
                live = try await AppleCaptions(engine: activeEngine, sink: sink)
                return
            } catch {
                activeEngine = .whisper
                message = error.localizedDescription + "，本次使用 Whisper。"
            }
        }
        do {
            let model = try await recordingModel()
            live = try LiveTranscriber(model: model, sink: sink)
        } catch {
            loading = nil
            sink.failure(error)
        }
    }

    private func sample() {
        guard let capture, state == .recording || state == .paused else { return }
        do {
            let audio = try capture.drain()
            elapsed = audio.frames / 16_000
            guard !audio.samples.isEmpty else { return }
            live?.append(audio.samples)
            let peak = audio.samples.reduce(Float.zero) { max($0, abs($1)) }
            let silent = meter.observe(peak: peak, frames: audio.samples.count)
            if quiet != silent { quiet = silent }
            let behind = live?.lagging == true
            if lagging != behind { lagging = behind }
            let power = CGFloat(20 * log10(max(peak, 0.00001)))
            levels.removeFirst()
            levels.append(max(0, min(1, (power + 55) / 48)))
        } catch {
            closeCapture()
            live?.stop()
            live = nil
            self.capture = nil
            recordingLock = nil
            recordingEntry = nil
            appendTarget = nil
            cancelQuit()
            state = .idle
            scheduleModelRelease()
            refresh()
            message = error.localizedDescription
        }
    }

    func togglePause() {
        guard quitPhase == .none, let engine, let recordingEntry, recordingEntry.id == selected?.id else { return }
        if state == .recording {
            timer?.invalidate()
            engine.pause()
            state = .paused
            sample()
            live?.pause()
        } else if state == .paused {
            do {
                try engine.start()
                startTimer()
                if !interrupted { message = "" }
                state = .recording
            } catch { message = "继续录音失败，请结束并保存已有录音。" }
        }
    }

    private func closeCapture() {
        timer?.invalidate()
        engine?.disconnect()
        engine = nil
        capture?.close()
    }

    func finish() {
        guard quitPhase == .none, pageState == .recording || pageState == .paused else { return }
        _ = finishRecording()
    }

    private func finishRecording() -> Task<Bool, Never>? {
        guard let entry = recordingEntry, let capture, engine != nil else { return nil }
        stopPlayback()
        let destination = appendTarget
        appendTarget = nil
        if selected?.id != entry.id { selected = entry }
        closeCapture()
        self.capture = nil
        state = .transcribing
        let session = live
        live = nil
        // Hold the audio lock until the manuscript is saved. A CLI client must
        // not race the last caption by treating the recording as abandoned.
        recordingEntry = nil
        var saved = false
        return Task {
            defer {
                recordingLock = nil
                retranscribing = false
                refresh(destination?.id ?? entry.id)
                if let selected { library.opened(selected.id) }
                state = .idle
                if saved && dictionary.automatic && quitPhase == .none && selected?.id == (destination?.id ?? entry.id) {
                    proofreadLocally(latest: true)
                }
                scheduleModelRelease()
            }
            do {
                message = ""
                let tail = try capture.drain()
                session?.append(tail.samples)
                let text = await session?.finish()
                session?.stop()
                let frames = session?.frames
                let reused = try await entry.finalizeRecording(liveText: text, liveFrames: frames,
                                                               recordedFrames: tail.frames, appendingTo: destination) { @MainActor [self] in
                    retranscribing = true
                    loading = nil
                }
                saved = true
                message = reused ? "" : InterfaceLanguage.current("实时字幕不完整，已用 Whisper 重新转录。", "Whisper filled in incomplete live captions.")
                return true
            } catch is Entry.TranscriptionFailed {
                do {
                    if destination == nil { try entry.saveBlankNote() }
                    prompt = destination == nil ? .failedNew : .failedAppend
                } catch { message = InterfaceLanguage.current("录音已保留，文字未保存。", "Audio retained. Could not save text. ") + error.localizedDescription }
                return false
            } catch {
                session?.stop()
                message = InterfaceLanguage.current("录音已保留，文字未保存。", "Audio retained. Could not save text. ") + error.localizedDescription
                return false
            }
        }
    }

    func process(_ entry: Entry, correction: Bool) {
        guard quitPhase == .none, state == .idle else { return }
        stopPlayback()
        message = ""
        if !correction {
            loading = nil
            captions = Captions()
            retranscribing = true
        }
        cancelProof()
        idleModelRelease?.cancel()
        idleModelRelease = nil
        state = correction ? .correcting : .transcribing
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    if correction { try entry.proofread() }
                    else if entry.status == "audio" { try entry.transcribe() }
                    else { try entry.retranscribe() }
                }.value
            } catch { message = error.localizedDescription }
            retranscribing = false
            refresh(entry.id)
            state = .idle
            if !correction && message.isEmpty && dictionary.automatic && selected?.id == entry.id {
                proofreadLocally(latest: true)
            }
            scheduleModelRelease()
        }
    }
}
