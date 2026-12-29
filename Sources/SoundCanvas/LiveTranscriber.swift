import Foundation
import WhisperBridge

struct Hypothesis {
    let text: String
    let language: String
}

final class WhisperModel {
    private let context: OpaquePointer

    init() throws {
        guard FileManager.default.isReadableFile(atPath: Entry.model),
              let context = autoreleasepool(invoking: { sc_load(Entry.model) }) else {
            throw Failure("无法加载本地模型 " + Entry.model)
        }
        self.context = context
    }

    deinit { autoreleasepool { sc_free(context) } }

    func decode(_ samples: [Float], language: String) throws -> Hypothesis {
        let count = autoreleasepool { sc_decode(context, samples, Int32(samples.count), language) }
        guard count >= 0, let detected = sc_language(context) else { throw Failure("实时识别失败") }
        let code = String(cString: detected)
        if language == "auto" && code != "en" && code != "zh" {
            return try decode(samples, language: "zh")
        }
        let text = (0..<count).map { String(cString: sc_text(context, $0)) }.joined()
        let result = Hypothesis(text: text.trimmingCharacters(in: .whitespacesAndNewlines), language: code)
        // A short Mandarin question can be misclassified as English and translated.
        // Check a weak English onset against a Mandarin decode before publishing.
        if language == "auto" && code == "en" && sc_first_token_confidence(context) < 0.6 {
            let alternative = try decode(samples, language: "zh")
            if alternative.text.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }) {
                return alternative
            }
        }
        return result
    }
}

// A preview may extend a stable prefix. Only a completed speech window can enter the file.
struct Transcript {
    private(set) var language = "auto"
    private(set) var captions = Captions()
    private(set) var missing = false
    private var previous = ""

    mutating func accept(_ result: Hypothesis, final: Bool) {
        let text = result.text
        if final {
            if text.hasWords {
                captions.paragraphs.append(text)
            } else {
                missing = true
            }
            captions.stable = ""
            captions.draft = ""
            previous = ""
            language = "auto"
            return
        }

        guard text.hasWords, language == "auto" || result.language == language else {
            previous = ""
            return
        }
        language = result.language
        let prefix = String(zip(previous, text).prefix { $0 == $1 }.map { $0.0 })
        if prefix.hasPrefix(captions.stable) { captions.stable = prefix }
        previous = text
        if text.hasPrefix(captions.stable) {
            captions.draft = String(text.dropFirst(captions.stable.count))
        }
    }
}

@MainActor
final class LiveTranscriber: CaptionSession {
    private let model: WhisperModel
    private let sink: CaptionSink
    private let windows: SpeechWindows
    private var transcript = Transcript()
    private var jobs: [SpeechWindow] = []
    private var working = false
    private var stopped = false
    private var finishing = false
    private(set) var frames = 0
    private var lastEnd = 0
    var lagging: Bool { !stopped && (working || !jobs.isEmpty) && frames - lastEnd > 5 * 16000 }

    init(model: WhisperModel, sink: CaptionSink) throws {
        self.model = model
        self.sink = sink
        windows = try SpeechWindows()
    }

    func append(_ samples: [Float]) {
        guard !stopped, !finishing else { return }
        frames += samples.count
        do {
            for window in try windows.append(samples) { enqueue(window) }
        } catch {
            stop()
            sink.failure(error)
        }
    }

    func pause() {
        guard !stopped else { return }
        if let window = windows.flush() { enqueue(window) }
    }

    func finish() async -> String? {
        guard !stopped, !finishing else { return nil }
        finishing = true
        pause()
        jobs.removeAll { !$0.final }
        let deadline = ContinuousClock.now + .seconds(15)
        while !stopped && (working || !jobs.isEmpty) {
            guard ContinuousClock.now < deadline, !Task.isCancelled else {
                stop()
                return nil
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        guard !stopped, !transcript.missing else { return nil }
        return transcript.captions.manuscript
    }

    func stop() {
        stopped = true
        jobs.removeAll()
    }

    private func enqueue(_ window: SpeechWindow) {
        guard !stopped else { return }
        if jobs.last?.final == false { jobs.removeLast() }
        if jobs.count >= 8 {
            stop()
            sink.failure(Failure("字幕积压过多"))
            return
        }
        if !working { lastEnd = max(lastEnd, window.start) }
        jobs.append(window)
        schedule()
    }

    private func schedule() {
        guard !working, !stopped, !jobs.isEmpty else { return }
        let window = jobs.removeFirst()
        let language = transcript.language
        working = true
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) { [model] in
                    try model.decode(window.samples, language: language)
                }.value
                guard !stopped else { return }
                lastEnd = window.end
                transcript.accept(result, final: window.final)
                sink.update(transcript.captions)
                working = false
                schedule()
            } catch {
                guard !stopped else { return }
                stop()
                sink.failure(error)
            }
        }
    }
}
