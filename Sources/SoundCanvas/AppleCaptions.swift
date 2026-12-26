import AVFoundation
import Speech

// Compare word timing with independent Silero windows. Punctuation alone cannot
// account for speech (for example, Mandarin heard in an English session).
struct VoiceCoverage {
    private var voice = IndexSet()
    private var recognized = IndexSet()

    mutating func expect(_ range: Range<Int>) {
        voice.insert(integersIn: range)
    }

    mutating func mark(_ text: String, start: Double, end: Double) {
        guard text.hasWords, start.isFinite, end.isFinite, end > start, start >= 0 else { return }
        let slack = 1.0
        recognized.insert(integersIn: max(0, Int((start - slack) * 16000))..<Int((end + slack) * 16000))
    }

    var complete: Bool { !voice.isEmpty && voice.isSubset(of: recognized) }
}

@MainActor
final class AppleCaptions: CaptionSession {
    private let analyzer: SpeechAnalyzer
    private let format: AVAudioFormat
    private let sink: CaptionSink
    private let windows: SpeechWindows
    private let input: AsyncStream<AnalyzerInput>.Continuation
    private var captions = Captions()
    private var coverage = VoiceCoverage()
    private var lastVoice = 0
    private var lastResult = 0
    private var finishing = false
    private var resultsEnded = false
    private var completed = false
    private var stopped = false
    private(set) var frames = 0
    var lagging: Bool { !stopped && lastVoice - lastResult > 5 * 16000 }

    init(engine: SubtitleEngine, sink: CaptionSink) async throws {
        let locale = Locale(identifier: engine == .chinese ? "zh-CN" : "en-US")
        guard let language = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw Failure("系统不支持所选语言")
        }
        let module = SpeechTranscriber(locale: language, transcriptionOptions: [],
                                       reportingOptions: [.volatileResults, .fastResults],
                                       attributeOptions: [.audioTimeRange])
        _ = try await AssetInventory.reserve(locale: language)
        guard await AssetInventory.status(forModules: [module]) == .installed,
              let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]),
              format.commonFormat == .pcmFormatInt16, format.sampleRate == 16000, format.channelCount == 1 else {
            throw Failure("Apple 本地语音资源不可用")
        }
        self.format = format
        self.sink = sink
        windows = try SpeechWindows()
        let analyzer = SpeechAnalyzer(modules: [module], options: .init(priority: .userInitiated,
                                                                       modelRetention: .whileInUse))
        self.analyzer = analyzer
        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self,
                                                            bufferingPolicy: .bufferingOldest(600))
        input = continuation
        try await analyzer.prepareToAnalyze(in: format)

        let results = Task { [weak self] in
            do {
                for try await result in module.results {
                    guard let self, !self.stopped else { return }
                    self.receive(result.text, end: result.range.end.seconds, final: result.isFinal)
                }
                self?.resultsEnded = true
                if self?.finishing == false { self?.fail() }
            } catch { self?.fail() }
        }
        Task { [weak self] in
            do {
                guard let last = try await analyzer.analyzeSequence(stream),
                      let self, self.finishing, !self.resultsEnded, !self.stopped else {
                    self?.fail()
                    return
                }
                try await analyzer.finalizeAndFinish(through: last)
                await results.value
                self.completed = true
            } catch { self?.fail() }
        }
    }

    private func receive(_ text: AttributedString, end: Double, final: Bool) {
        guard !stopped else { return }
        let value = String(text.characters)
            .replacingOccurrences(of: " +([，。？！、；：])", with: "$1", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if end.isFinite { lastResult = Int(end * 16000) }
        if final {
            for run in text.runs {
                guard let range = run.audioTimeRange else { continue }
                coverage.mark(String(text[run.range].characters), start: range.start.seconds, end: range.end.seconds)
            }
            if value.hasWords {
                captions.paragraphs.append(value)
            } else if let last = captions.paragraphs.last, value.count == 1, !last.hasSuffix(value) {
                captions.paragraphs[captions.paragraphs.count - 1] += value
            }
            captions.draft = ""
        } else {
            captions.draft = value.hasWords ? value : ""
        }
        sink.update(captions)
    }

    func append(_ samples: [Float]) {
        guard !finishing, !stopped, !samples.isEmpty else { return }
        do {
            for window in try windows.append(samples) {
                lastVoice = window.end
                if window.final { coverage.expect(window.start..<window.end) }
            }
        } catch { fail(); return }

        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let data = buffer.int16ChannelData?[0] else { fail(); return }
        buffer.frameLength = buffer.frameCapacity
        for (i, sample) in samples.enumerated() { data[i] = Int16(max(-1, min(1, sample)) * 32767) }
        let time = CMTime(value: Int64(frames), timescale: 16000)
        guard case .enqueued = input.yield(AnalyzerInput(buffer: buffer, bufferStartTime: time)) else {
            fail()
            return
        }
        frames += samples.count
    }

    func pause() {
        if let window = windows.flush() { coverage.expect(window.start..<window.end) }
    }

    func finish() async -> String? {
        guard !stopped, !finishing else { return nil }
        finishing = true
        pause()
        input.finish()
        let deadline = ContinuousClock.now + .seconds(15)
        while !completed && !stopped {
            guard ContinuousClock.now < deadline, !Task.isCancelled else {
                stop()
                return nil
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return !stopped && coverage.complete ? captions.manuscript : nil
    }

    private func fail() {
        guard !stopped else { return }
        stop()
        sink.failure(Failure("Apple 字幕中断"))
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        input.finish()
        if !completed { Task { [analyzer] in await analyzer.cancelAndFinishNow() } }
    }
}
