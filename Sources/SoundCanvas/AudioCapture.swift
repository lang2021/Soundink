import AVFoundation

// Both the WAV and the recognizer receive the same mono 16 kHz samples.
final class AudioCapture {
    private let lock = NSLock()
    private let converter: AVAudioConverter
    private let output: AVAudioPCMBuffer
    private var file: AVAudioFile?
    private var samples: [Float] = []
    private var error: Error?
    private var frames = 0

    init(input: AVAudioFormat, destination: URL) throws {
        guard input.sampleRate > 0, input.channelCount > 0,
              let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1),
              let converter = AVAudioConverter(from: input, to: format),
              let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8192) else {
            throw Failure("无法初始化麦克风格式")
        }
        self.converter = converter
        self.output = output
        file = try AVAudioFile(forWriting: destination, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false
        ], commonFormat: .pcmFormatFloat32, interleaved: false)
    }

    func receive(_ input: AVAudioPCMBuffer) {
        lock.withLock {
            guard let file, error == nil else { return }
            var supplied = false
            var conversionError: NSError?
            repeat {
                let status = converter.convert(to: output, error: &conversionError) { _, state in
                    state.pointee = supplied ? .noDataNow : .haveData
                    if supplied { return nil }
                    supplied = true
                    return input
                }
                if status == .error {
                    error = conversionError ?? Failure("音频转换失败")
                    return
                }
                let count = Int(output.frameLength)
                if count > 0 {
                    do {
                        try file.write(from: output)
                        frames += count
                        samples.append(contentsOf: UnsafeBufferPointer(start: output.floatChannelData![0], count: count))
                    } catch {
                        self.error = error
                        return
                    }
                }
                if status != .haveData || count == 0 { break }
            } while true
        }
    }

    func drain() throws -> (samples: [Float], frames: Int) {
        try lock.withLock {
            if let error { throw error }
            let result = samples
            samples = []
            return (result, frames)
        }
    }

    func close() {
        lock.withLock { file = nil }
    }
}
