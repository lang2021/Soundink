import Foundation
import WhisperBridge

struct SpeechWindow {
    let samples: [Float]
    let final: Bool
    let start: Int
    var end: Int { start + samples.count }
}

final class SpeechWindows {
    private let vad: OpaquePointer
    // Silero v6.2 uses 32 ms frames at 16 kHz. Allow brief pauses inside a phrase.
    private let frameSize = 512
    private let hangoverFrames = 30
    private let preRollFrames = 10
    private let paddingFrames = 7
    private var processed = 0
    private var remainder: [Float] = []
    private var audio: [Float] = []
    private var voicedFrames = 0
    private var quietFrames = 0
    private var lastUpdate = 0
    private var lastVoice = 0

    init() throws {
        let path = ProcessInfo.processInfo.environment["SOUNDCANVAS_VAD"]
            ?? Entry.home.appending(path: ".cache/whisper-cpp/ggml-silero-v6.2.0.bin").path
        guard let context = sc_vad_load(path) else { throw Failure("无法加载人声检测模型 " + path) }
        vad = context
    }

    deinit { sc_vad_free(vad) }

    func append(_ samples: [Float], preview: Bool = true) throws -> [SpeechWindow] {
        remainder += samples
        var windows: [SpeechWindow] = []
        let count = remainder.count / frameSize * frameSize
        try remainder.withUnsafeBufferPointer { buffer in
            for offset in stride(from: 0, to: count, by: frameSize) {
                processed += frameSize
                let frame = UnsafeBufferPointer(start: buffer.baseAddress! + offset, count: frameSize)
                let score = sc_vad_score(vad, frame.baseAddress, Int32(frameSize))
                guard score >= 0 else { throw Failure("人声检测失败") }
                audio.append(contentsOf: frame)
                let energetic = frame.reduce(Float.zero) { $0 + $1 * $1 } > Float(frameSize) * 0.000004
                if score >= 0.4 || (voicedFrames >= 3 && energetic) {
                    lastVoice = audio.count
                    voicedFrames += 1
                    quietFrames = 0
                } else {
                    quietFrames += 1
                }

                if voicedFrames < 3 {
                    // Retain the start of a word while waiting for the detector.
                    if quietFrames > 5 { voicedFrames = 0 }
                    if audio.count > frameSize * preRollFrames {
                        audio.removeFirst(frameSize)
                        lastVoice = max(0, lastVoice - frameSize)
                    }
                    continue
                }
                if quietFrames >= hangoverFrames || audio.count >= 12 * 16000 {
                    if let window = finish() { windows.append(window) }
                } else if preview && audio.count - lastUpdate >= 20_000 && quietFrames < 8 {
                    windows.append(SpeechWindow(samples: audio, final: false, start: processed - audio.count))
                    lastUpdate = audio.count
                }
            }
        }
        remainder.removeFirst(count)
        return windows
    }

    private func finish() -> SpeechWindow? {
        defer {
            audio = []
            voicedFrames = 0
            quietFrames = 0
            lastUpdate = 0
            lastVoice = 0
        }
        guard voicedFrames >= 3 else { return nil }
        let end = min(audio.count, lastVoice + frameSize * paddingFrames)
        return SpeechWindow(samples: Array(audio.prefix(end)), final: true, start: processed - audio.count)
    }

    func flush() -> SpeechWindow? {
        processed += remainder.count
        audio += remainder
        remainder = []
        return finish()
    }
}
