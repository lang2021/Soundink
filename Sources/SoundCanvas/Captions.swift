import Foundation

enum SubtitleEngine: String, CaseIterable {
    case whisper = "Whisper · 自动"
    case chinese = "Apple · 中文"
    case english = "Apple · 英文"
}

struct Captions: Equatable {
    var paragraphs: [String] = []
    var stable = ""
    var draft = ""

    var isEmpty: Bool { paragraphs.isEmpty && stable.isEmpty && draft.isEmpty }
    var visible: String { (paragraphs + [stable + draft]).filter { !$0.isEmpty }.joined(separator: "\n") }
    var manuscript: String? {
        guard !paragraphs.isEmpty, stable.isEmpty, draft.isEmpty else { return nil }
        return paragraphs.joined(separator: "\n")
    }
}

extension String {
    var hasWords: Bool { contains { $0.isLetter || $0.isNumber } }
}

@MainActor
protocol CaptionSession: AnyObject {
    var frames: Int { get }
    var lagging: Bool { get }
    func append(_ samples: [Float])
    func pause()
    func finish() async -> String?
    func stop()
}

struct InputMeter {
    private var quiet = 0
    mutating func observe(peak: Float, frames: Int) -> Bool {
        quiet = peak < 0.001 ? quiet + frames : 0
        return quiet >= 10 * 16000
    }
}

// No callbacks after a failed session. The WAV continues independently.
@MainActor
struct CaptionSink {
    let update: (Captions) -> Void
    let failure: (Error) -> Void
}
