import Foundation
import WhisperBridge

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

    struct Segment {
        let text: String
        let end: Int
    }

    func decode(_ samples: [Float]) throws -> [Segment] {
        let count = sc_decode(context, samples, Int32(samples.count))
        guard count >= 0 else { throw Failure("实时识别失败") }
        return (0..<count).map { index in
            let text = String(cString: sc_text(context, index))
            return Segment(text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                           end: Int(sc_end_sample(context, index)))
        }
    }
}

@MainActor
final class LiveTranscriber {
    private let model: WhisperModel
    private let update: (String) -> Void
    private let failure: (Error) -> Void
    private var pending: [Float] = []
    private var stable = ""
    private var newSamples = 0
    private var working = false
    private var stopped = false
    private let rate = 16_000

    init(model: WhisperModel, update: @escaping (String) -> Void, failure: @escaping (Error) -> Void) {
        self.model = model
        self.update = update
        self.failure = failure
    }

    func append(_ samples: [Float]) {
        guard !stopped else { return }
        pending.append(contentsOf: samples)
        newSamples += samples.count
        schedule()
    }

    func stop() { stopped = true }

    private func schedule() {
        guard !working, !stopped, newSamples >= rate * 5 / 4 else { return }
        let window = Array(pending.prefix(rate * 12))
        newSamples = 0
        if window.allSatisfy({ abs($0) < 0.001 }) {
            pending.removeFirst(window.count)
            return
        }
        working = true
        Task {
            do {
                let segments = try await Task.detached(priority: .userInitiated) { [model] in
                    try model.decode(window)
                }.value
                guard !stopped else { return }
                apply(segments, length: window.count)
                working = false
                if pending.count >= rate * 12 { newSamples = pending.count }
                schedule()
            } catch {
                stopped = true
                failure(error)
            }
        }
    }

    private func apply(_ segments: [WhisperModel.Segment], length: Int) {
        var consumed = 0
        var committed = 0
        if length >= rate * 7 {
            for segment in segments {
                guard segment.end <= length - rate * 2 else { break }
                consumed = max(consumed, segment.end)
                committed += 1
            }
        }
        // A long uninterrupted sentence may have no earlier timestamp boundary.
        if length == rate * 12 && consumed == 0 {
            consumed = length
            committed = segments.count
        }
        let text = segments.map(\.text)
        if consumed > 0 {
            pending.removeFirst(consumed)
            let prefix = text.prefix(committed).joined()
            if !prefix.isEmpty { stable += prefix + "\n" }
        }
        update(stable + text.dropFirst(committed).joined())
    }
}
