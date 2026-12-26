import AVFoundation
import AppKit

@MainActor
final class Recorder: ObservableObject {
    enum State { case idle, requesting, recording, paused, transcribing, correcting }
    @Published var state = State.idle
    @Published var entries: [Entry] = []
    @Published var selected: Entry?
    @Published var message = ""
    @Published var elapsed = 0
    @Published var levels = [CGFloat](repeating: 0, count: 160)
    @Published var transcript = ""
    private var engine: AVAudioEngine?
    private var capture: AudioCapture?
    private var live: LiveTranscriber?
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

    func refresh(_ id: String? = nil) {
        do {
            entries = try Entry.list()
            selected = entries.first { $0.id == (id ?? selected?.id) } ?? entries.first
        } catch { message = error.localizedDescription }
    }

    func start() {
        guard state == .idle else { return }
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
                transcript = ""
                startLive(capture)
                recordingLock = lock
                selected = entry
                elapsed = 0
                levels = Array(repeating: 0, count: 160)
                state = .recording
                startTimer()
            } catch {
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

    private func startLive(_ session: AudioCapture) {
        if loading == nil { preload() }
        Task {
            do {
                guard let model = try await loading?.value, capture === session else { return }
                try attach(model)
                sample()
            } catch {
                guard capture === session else { return }
                message = error.localizedDescription
                loading = nil
            }
        }
    }

    private func attach(_ model: WhisperModel) throws {
        live = try LiveTranscriber(model: model, update: { [weak self] text in
            self?.transcript = text
        }, failure: { [weak self] error in
            self?.message = error.localizedDescription
        })
    }

    private func sample() {
        guard let capture, state == .recording || state == .paused else { return }
        guard live != nil || loading == nil else { return }
        do {
            let audio = try capture.drain()
            elapsed = audio.frames / 16_000
            guard !audio.samples.isEmpty else { return }
            live?.append(audio.samples)
            let peak = audio.samples.reduce(Float.zero) { max($0, abs($1)) }
            let power = CGFloat(20 * log10(max(peak, 0.00001)))
            levels.removeFirst()
            levels.append(max(0, min(1, (power + 55) / 48)))
        } catch {
            closeCapture()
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
                if live != nil { message = "" }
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
        capture = nil
        recordingLock = nil
        live?.stop()
        live = nil
        loading = nil
    }

    func finish() {
        guard let entry = selected, engine != nil else { return }
        closeCapture()
        refresh(entry.id)
        process(entry, correction: false)
    }

    func process(_ entry: Entry, correction: Bool) {
        message = ""
        if !correction { loading = nil }
        state = correction ? .correcting : .transcribing
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    if correction { try entry.proofread() }
                    else { try entry.transcribe() }
                }.value
            } catch { message = error.localizedDescription }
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
