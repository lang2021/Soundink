import AVFoundation
import AppKit
import Combine

@MainActor
final class Recorder: ObservableObject {
    enum State { case idle, requesting, recording, paused, transcribing, correcting }
    @Published var state = State.idle
    @Published var entries: [Entry] = []
    let editor = JournalEditor()
    let reading = ReadingPreferences()
    let actions = PassthroughSubject<DiaryAction, Never>()
    let library = LibrarySearch()
    let find = PageSearch()
    @Published private(set) var changedExternally = false
    @Published private(set) var generation = 0
    @Published private(set) var retranscribing = false
    @Published var selected: Entry? {
        didSet {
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
    private var engine: AVAudioEngine?
    private var capture: AudioCapture?
    private var live: CaptionSession?
    private var loading: Task<WhisperModel, Error>?
    private var recordingLock: FileHandle?
    private var timer: Timer?
    private var player: AVAudioPlayer?

    init() {
        preload()
        refresh()
    }

    private func preload() {
        loading = Task.detached(priority: .userInitiated) { try WhisperModel() }
    }

    // Release the GPU context before ggml tears down its Metal device at exit.
    func unloadModel() async {
        let pending = loading
        loading = nil
        _ = await pending?.result
    }

    func refresh(_ id: String? = nil) {
        do {
            entries = try Entry.list()
            selected = entries.first { $0.id == (id ?? selected?.id) } ?? entries.first
        } catch { message = error.localizedDescription }
    }

    func checkForUpdates() {
        guard state == .idle else { return }
        do {
            let fresh = try Entry.list()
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
        guard state == .idle, !editor.dirty else { return }
        editor.cancel()
        message = ""
        refresh()
    }

    func discardFailedEdits() {
        guard editor.saveError != nil, state == .idle else { return }
        editor.cancel()
        reload()
    }

    @discardableResult
    func saveEdits() -> Bool {
        guard editor.editing else { return true }
        // Let AppKit finish any composition before snapshotting or switching entries.
        if let text = find.textView {
            if let window = text.window, window.firstResponder === text,
               !window.makeFirstResponder(nil) { return false }
            guard !text.hasMarkedText() else { return false }
        }
        do {
            let changed = editor.dirty
            try editor.save()
            message = ""
            if changed { refresh(selected?.id) }
            return true
        } catch {
            editor.saveError = error.localizedDescription
            checkForUpdates()
            return false
        }
    }

    func select(_ id: String) {
        guard state == .idle, id != selected?.id, saveEdits(),
              let target = entries.first(where: { $0.id == id }) else { return }
        player?.stop()
        message = ""
        selected = target
    }

    func readyToClose() -> Bool {
        guard state == .idle else {
            message = "请先结束录音或等待处理完成。"
            return false
        }
        return saveEdits()
    }

    func start(using choice: SubtitleEngine) {
        guard state == .idle, saveEdits() else { return }
        player?.stop()
        let started = Date()
        state = .requesting
        message = ""
        Task {
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                state = .idle
                message = "请在系统设置 → 隐私与安全性 → 麦克风中允许 SoundCanvas 录音。"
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
                let entry = try Entry.create(at: started)
                let capture = try AudioCapture(input: format, destination: entry.audio)
                let lock = try entry.lock(recording: true)
                node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                    capture.receive(buffer)
                }
                do { try engine.start() }
                catch {
                    node.removeTap(onBus: 0)
                    capture.close()
                    throw error
                }
                self.engine = engine
                self.capture = capture
                recordingLock = lock
                entries.insert(entry, at: 0)
                selected = entry
                elapsed = 0
                levels = Array(repeating: 0, count: 160)
                state = .recording
                startTimer()
            } catch {
                live?.stop()
                live = nil
                state = .idle
                message = error.localizedDescription
            }
        }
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
        if loading == nil { preload() }
        do {
            if let model = try await loading?.value {
                live = try LiveTranscriber(model: model, sink: sink)
            }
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
            preload()
            state = .idle
            refresh()
            message = error.localizedDescription
        }
    }

    func togglePause() {
        guard let engine else { return }
        if state == .recording {
            engine.pause()
            state = .paused
            sample()
            live?.pause()
        } else if state == .paused {
            do {
                try engine.start()
                if !interrupted { message = "" }
                state = .recording
            } catch { message = "继续录音失败，请结束并保存已有录音。" }
        }
    }

    private func closeCapture() {
        timer?.invalidate()
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        capture?.close()
    }

    func finish() {
        guard let entry = selected, let capture, engine != nil else { return }
        closeCapture()
        self.capture = nil
        state = .transcribing
        let session = live
        live = nil
        // Hold the audio lock until the manuscript is saved. A CLI client must
        // not race the last caption by treating the recording as abandoned.
        Task {
            defer {
                recordingLock = nil
                retranscribing = false
                refresh(entry.id)
                state = .idle
                if loading == nil { preload() }
            }
            do {
                message = ""
                let tail = try capture.drain()
                session?.append(tail.samples)
                let text = await session?.finish()
                session?.stop()
                let frames = session?.frames
                let reused = try await entry.finalizeRecording(liveText: text, liveFrames: frames,
                                                               recordedFrames: tail.frames) { @MainActor [self] in
                    retranscribing = true
                    loading = nil
                }
                message = reused ? "" : "实时字幕不完整，已用 Whisper 重新转录。"
            } catch {
                session?.stop()
                message = "录音已保留，文字未保存。" + error.localizedDescription
            }
        }
    }

    func process(_ entry: Entry, correction: Bool) {
        message = ""
        if !correction {
            loading = nil
            captions = Captions()
            retranscribing = true
        }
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
            if loading == nil { preload() }
        }
    }

    func playback(_ entry: Entry) {
        if player?.isPlaying == true {
            player?.stop()
            return
        }
        do {
            player = try AVAudioPlayer(contentsOf: entry.audio)
            if player?.play() != true { throw Failure("无法播放录音") }
        } catch { message = error.localizedDescription }
    }
}
