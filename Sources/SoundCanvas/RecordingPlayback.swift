import Accelerate
import AVFoundation
import SwiftUI

/// A visible card owns its timeline. Recorder coordinates playback across cards.
@MainActor
final class RecordingPlayback: ObservableObject {
    @Published private(set) var audio: URL?
    @Published private(set) var levels: [CGFloat] = []
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var position: TimeInterval = 0
    @Published private(set) var playing = false
    @Published private(set) var failed = false
    private var player: AVAudioPlayer?
    private var clock: Task<Void, Never>?

    func load(_ url: URL) async {
        guard !Task.isCancelled else { return }
        stop()
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        audio = url
        do {
            let current = try AVAudioPlayer(contentsOf: url)
            guard current.duration > 0 else { throw Failure("录音为空") }
            player = current
            duration = current.duration
            let work = Task.detached(priority: .utility) { try Self.envelope(url) }
            let samples = try await withTaskCancellationHandler(operation: {
                try await work.value
            }, onCancel: { work.cancel() })
            if !Task.isCancelled && player === current { levels = samples }
        } catch {
            if !Task.isCancelled && audio == url { failed = player == nil }
        }
    }

    // Read mono recordings in bounded chunks. A long diary never becomes one large PCM array.
    nonisolated static func envelope(_ url: URL) throws -> [CGFloat] {
        let file = try AVAudioFile(forReading: url)
        let frames = file.length
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                      frameCapacity: 16384) else { return [] }
        let count = min(320, Int(frames))
        var values = [CGFloat]()
        values.reserveCapacity(count)
        for i in 1...count {
            let end = frames * Int64(i) / Int64(count)
            var energy = 0.0
            let start = file.framePosition
            while file.framePosition < end {
                try Task.checkCancellation()
                let length = min(end - file.framePosition, Int64(buffer.frameCapacity))
                try file.read(into: buffer, frameCount: AVAudioFrameCount(length))
                guard buffer.frameLength > 0, let channel = buffer.floatChannelData?[0] else { return [] }
                var sum: Float = 0
                vDSP_svesq(channel, 1, &sum, vDSP_Length(buffer.frameLength))
                energy += Double(sum)
            }
            values.append(CGFloat(sqrt(energy / Double(end - start))))
        }
        // A single click should not flatten the whole recording. Keep quiet rooms quiet.
        let reference = max(0.01, values.sorted()[count * 99 / 100])
        return values.map { min(1, $0 / reference) }
    }

    func toggle() {
        guard let player else { return }
        if playing { pause(); return }
        if position >= duration { seek(to: 0) }
        guard player.play() else { failed = true; return }
        failed = false
        playing = true
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(80))
                guard !Task.isCancelled, let self, self.player === player else { return }
                if !player.isPlaying {
                    position = duration
                    playing = false
                    return
                }
                position = player.currentTime
            }
        }
    }

    func pause() {
        guard playing, let player else { return }
        clock?.cancel()
        player.pause()
        position = player.currentTime
        playing = false
    }

    func seek(to seconds: TimeInterval) {
        guard let player, seconds.isFinite else { return }
        if seconds >= duration { pause() }
        position = min(duration, max(0, seconds))
        player.currentTime = position
    }

    func stop() {
        clock?.cancel()
        clock = nil
        player?.stop()
        player = nil
        audio = nil
        playing = false
        position = 0
        duration = 0
        levels = []
        failed = false
    }

    static func time(_ seconds: TimeInterval, hours: Bool) -> String {
        let total = Int(seconds)
        return hours ? String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
                     : String(format: "%02d:%02d", total / 60, total % 60)
    }
}
