import AVFoundation
import AppKit

@MainActor
final class Recorder: NSObject, ObservableObject, AVAudioRecorderDelegate {
    enum State { case idle, requesting, recording, paused, transcribing, correcting }
    @Published var state = State.idle
    @Published var entries: [Entry] = []
    @Published var selected: Entry?
    @Published var message = ""
    @Published var elapsed = 0
    @Published var levels = [CGFloat](repeating: 0, count: 160)
    private var recorder: AVAudioRecorder?
    private var recordingLock: FileHandle?
    private var timer: Timer?
    private var player: AVAudioPlayer?

    override init() {
        super.init()
        refresh()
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
                let entry = try Entry.create(at: started)
                let audio = try AVAudioRecorder(url: entry.audio, settings: [
                    AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000,
                    AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false
                ])
                audio.delegate = self
                audio.isMeteringEnabled = true
                guard audio.prepareToRecord() else { throw Failure("无法创建录音文件") }
                let lock = try entry.lock(recording: true)
                guard audio.record() else { throw Failure("无法启动麦克风") }
                recordingLock = lock
                recorder = audio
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

    private func sample() {
        guard let recorder, state == .recording else { return }
        recorder.updateMeters()
        elapsed = Int(recorder.currentTime)
        let power = CGFloat(recorder.peakPower(forChannel: 0))
        levels.removeFirst()
        levels.append(max(0, min(1, (power + 55) / 48)))
    }

    func togglePause() {
        guard let recorder else { return }
        if state == .recording {
            sample()
            recorder.pause()
            state = .paused
        } else if state == .paused {
            if recorder.record() {
                message = ""
                state = .recording
            }
            else { message = "继续录音失败，请结束并保存已有录音。" }
        }
    }

    func finish() {
        guard let recorder, let entry = selected else { return }
        timer?.invalidate()
        recorder.stop()
        self.recorder = nil
        recordingLock = nil
        refresh(entry.id)
        process(entry, correction: false)
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        Task { @MainActor in
            guard self.recorder === recorder else { return }
            timer?.invalidate()
            self.recorder = nil
            recordingLock = nil
            state = .idle
            refresh()
            message = "录音中断，请检查录音并重试转录。"
        }
    }

    func process(_ entry: Entry, correction: Bool) {
        message = ""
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
