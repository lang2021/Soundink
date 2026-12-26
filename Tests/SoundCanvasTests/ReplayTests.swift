import AVFoundation
import XCTest
@testable import SoundCanvas

final class ReplayTests: XCTestCase {
    @MainActor
    func testLiveMixedLanguageAndPause() async throws {
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_FIXTURE"],
                                 "请使用 script/quality_gate.sh 生成测试音频")
        let source = try AVAudioFile(forReading: URL(fileURLWithPath: path))
        let destination = URL(fileURLWithPath: path).deletingLastPathComponent().appending(path: "replay.wav")
        let capture = try AudioCapture(input: source.processingFormat, destination: destination)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: 1024))
        let model = try WhisperModel()
        var history: [String] = []
        var firstPreview = false
        let live = try LiveTranscriber(model: model, sink: CaptionSink(update: { captions in
            let text = captions.visible
            if history.isEmpty { firstPreview = !captions.draft.isEmpty }
            if !text.isEmpty && text != history.last { history.append(text) }
        }, failure: { XCTFail($0.localizedDescription) }))
        let start = Date()
        var pauses = 0
        var firstUpdate: Double?
        var lastSpeech = ""
        while source.framePosition < source.length {
            try source.read(into: buffer)
            capture.receive(buffer)
            let data = try capture.drain()
            live.append(data.samples)
            let seconds = Double(data.frames) / 16000
            if pauses < 2 && seconds > (pauses == 0 ? 2.6 : 3.0) {
                live.pause()
                pauses += 1
                try await Task.sleep(for: .milliseconds(200))
                let pausedFrames = try capture.drain().frames
                XCTAssertEqual(data.frames, pausedFrames)
            }
            if !history.isEmpty && firstUpdate == nil { firstUpdate = seconds }
            if seconds >= Double(source.length) / 16000 - 1 && lastSpeech.isEmpty {
                lastSpeech = history.last ?? ""
            }
            let wait = seconds + Double(pauses) * 0.2 - Date().timeIntervalSince(start)
            if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
        }
        let settled = await live.finish()
        XCTAssertEqual(settled, history.last)
        XCTAssertEqual(live.frames, Int(source.length))
        live.stop()
        capture.close()
        XCTAssertEqual(pauses, 2)
        XCTAssertEqual(try AVAudioFile(forReading: destination).length, source.length)
        XCTAssertTrue(firstPreview)
        XCTAssertLessThan(try XCTUnwrap(firstUpdate), 3.5)
        XCTAssertGreaterThanOrEqual(history.count, 3)
        XCTAssertEqual(lastSpeech, history.last)
        let final = try XCTUnwrap(history.last)
        XCTAssertTrue(final.lowercased().contains("hello, how are you"))
        XCTAssertTrue(final.contains("你在"))
        XCTAssertTrue(final.contains("今天") && final.contains("工作"))
        for text in history {
            XCTAssertFalse(text.contains("点赞") || text.contains("订阅") || text.contains("明镜"))
            XCTAssertFalse(text.contains("你好") || text.contains("怎么样"))
            XCTAssertTrue(text.lowercased().hasPrefix("hello"))
        }
        print("Live updates: \(history.count), first at \(firstUpdate ?? 0)s, pauses: \(pauses)")
    }
}
