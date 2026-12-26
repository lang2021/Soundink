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
              let context = sc_load(Entry.model) else {
            throw Failure("无法加载本地模型 " + Entry.model)
        }
        self.context = context
    }

    deinit { sc_free(context) }

    func decode(_ samples: [Float], language: String) throws -> Hypothesis {
        let count = sc_decode(context, samples, Int32(samples.count), language)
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

// Only publish a shared prefix. Never replace a displayed prefix with a conflicting draft.
struct Transcript {
    private(set) var language = "auto"
    private var previous = ""
    private var confirmed = ""
    private var complete: [String] = []

    mutating func accept(_ result: Hypothesis, final: Bool) -> String {
        let text = result.text
        if !text.isEmpty && language == "auto" { language = result.language }
        if final {
            if !text.isEmpty { complete.append(text) }
            confirmed = ""
            previous = ""
            language = "auto"
        } else {
            let prefix = String(zip(previous, text).prefix { $0 == $1 }.map { $0.0 })
            if prefix.hasPrefix(confirmed) { confirmed = prefix }
            previous = text
        }
        return (complete + [confirmed]).filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

@MainActor
final class LiveTranscriber {
    private let model: WhisperModel
    private let update: (String) -> Void
    private let failure: (Error) -> Void
    private let windows: SpeechWindows
    private var transcript = Transcript()
    private var jobs: [SpeechWindow] = []
    private var lastPublished = ""
    private var working = false
    private var stopped = false

    init(model: WhisperModel, update: @escaping (String) -> Void, failure: @escaping (Error) -> Void) throws {
        self.model = model
        self.update = update
        self.failure = failure
        windows = try SpeechWindows()
    }

    func append(_ samples: [Float]) {
        guard !stopped else { return }
        do {
            for window in try windows.append(samples) { enqueue(window) }
        } catch {
            stop()
            failure(error)
        }
    }

    func pause() {
        if let window = windows.flush() { enqueue(window) }
    }

    func stop() {
        stopped = true
        jobs.removeAll()
    }

    private func enqueue(_ window: SpeechWindow) {
        if jobs.last?.final == false { jobs.removeLast() }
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
                let text = transcript.accept(result, final: window.final)
                if text != lastPublished {
                    lastPublished = text
                    update(text)
                }
                working = false
                schedule()
            } catch {
                guard !stopped else { return }
                stop()
                failure(error)
            }
        }
    }
}
