import AVFoundation
import Speech
import XCTest
@testable import SoundCanvas

final class FinishTests: XCTestCase {
    private func fixture(_ name: String) throws -> URL {
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_FIXTURE"])
        return URL(fileURLWithPath: path).deletingLastPathComponent().appending(path: name)
    }

    @MainActor
    func testStopWithoutTrailingSilence() async throws {
        let source = try fixture("chinese.wav")
        let root = source.deletingLastPathComponent().appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("今天".utf8).write(to: root.appending(path: "started"))
        let entry = try Entry(root)
        try FileManager.default.copyItem(at: source, to: entry.audio)
        var last = Captions()
        let live = try LiveTranscriber(model: WhisperModel(), sink: CaptionSink(
            update: { last = $0 }, failure: { XCTFail($0.localizedDescription) }))
        try await feed(source, into: live)
        let start = Date()
        let settled = await live.finish()
        let text = try XCTUnwrap(settled)
        XCTAssertTrue(text.contains("散步"))
        XCTAssertEqual(last.visible, text)
        XCTAssertFalse(try entry.saveLive(text, frames: live.frames - 1))
        XCTAssertFalse(try entry.saveLive("。。。", frames: live.frames))
        let reused = try await entry.finalizeRecording(liveText: text, liveFrames: live.frames,
                                                       recordedFrames: live.frames)
        XCTAssertTrue(reused)
        print("Stop to Markdown", Date().timeIntervalSince(start))
        let saved = try Entry(root)
        let raw = try saved.read(raw: true)
        XCTAssertEqual(raw, "# 今天\n\n" + text + "\n")
        XCTAssertThrowsError(try entry.saveLive("另一稿", frames: live.frames))
        try saved.revise("手动修改", basedOn: XCTUnwrap(saved.revisions().last))
        try Entry(root).retranscribe()
        let fresh = try Entry(root)
        XCTAssertEqual(try fresh.read(raw: true), raw)
        XCTAssertEqual(try fresh.revisions()[1].read(), "手动修改")
        XCTAssertTrue(try fresh.read().contains("散步"))
    }

    func testIncompleteFeedRetranscribesInsteadOfSavingPartialText() async throws {
        let source = try fixture("english.wav")
        let root = source.deletingLastPathComponent().appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("今天".utf8).write(to: root.appending(path: "started"))
        let entry = try Entry(root)
        try FileManager.default.copyItem(at: source, to: entry.audio)
        let frames = Int(try AVAudioFile(forReading: source).length)
        let reused = try await entry.finalizeRecording(liveText: "不完整", liveFrames: frames - 1,
                                                       recordedFrames: frames)
        XCTAssertFalse(reused)
        let raw = try Entry(root).read(raw: true)
        XCTAssertTrue(raw.lowercased().contains("hello"))
        XCTAssertFalse(raw.contains("不完整"))
    }

    @MainActor
    private func feed(_ url: URL, into live: CaptionSession) async throws {
        let source = try AVAudioFile(forReading: url)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: 1024))
        let start = ContinuousClock.now
        while source.framePosition < source.length {
            try source.read(into: buffer)
            try await Task.sleep(until: start + .seconds(Double(source.framePosition) / 16000), clock: .continuous)
            live.append(Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))))
        }
    }

    @MainActor
    func testInstalledAppleLanguages() async throws {
        for (engine, code, name, end) in [(SubtitleEngine.chinese, "zh-CN", "chinese.wav", "散步"),
                                           (.english, "en-US", "english.wav", "hello")] {
            guard let lang = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: code)) else {
                throw XCTSkip("系统不支持 " + code)
            }
            let model = SpeechTranscriber(locale: lang, transcriptionOptions: [],
                                          reportingOptions: [.volatileResults, .fastResults],
                                          attributeOptions: [.audioTimeRange])
            _ = try await AssetInventory.reserve(locale: lang)
            guard await AssetInventory.status(forModules: [model]) == .installed else {
                throw XCTSkip("未安装本地语音资源 " + code)
            }
            var last = Captions()
            var first: Date?
            let session = try await AppleCaptions(engine: engine, sink: CaptionSink(update: {
                last = $0
                if first == nil && $0.visible.hasWords { first = Date() }
            }, failure: { XCTFail($0.localizedDescription) }))
            let start = Date()
            try await feed(fixture(name), into: session)
            let settled = await session.finish()
            session.stop()
            print("Apple", code, first?.timeIntervalSince(start) ?? -1, last.visible)
            XCTAssertTrue(try XCTUnwrap(settled).lowercased().contains(end))
            XCTAssertEqual(last.manuscript, settled)
        }
    }
}
