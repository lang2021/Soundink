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
        XCTAssertEqual(raw, "# 今天\n\n![录音](./audio.wav)\n\n" + text + "\n")
        XCTAssertThrowsError(try entry.saveLive("另一稿", frames: live.frames))
        try saved.revise("手动修改", basedOn: XCTUnwrap(saved.revisions().last))
        try Entry(root).retranscribe()
        let fresh = try Entry(root)
        XCTAssertEqual(try fresh.read(raw: true), raw)
        XCTAssertEqual(try fresh.revisions()[1].read(), "手动修改")
        XCTAssertTrue(try fresh.read().contains("散步"))
        XCTAssertTrue(try fresh.read().contains("![录音](../audio.wav)"))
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

private final class TestInput: RecordingInput {
    var running = true
    var disconnected = false
    func pause() { running = false }
    func start() { running = true }
    func disconnect() { running = false; disconnected = true }
}

@MainActor
private final class TestSession: CaptionSession {
    var frames = 0
    var lagging = false
    func append(_ samples: [Float]) { frames += samples.count }
    func pause() {}
    func finish() async -> String? { "第一段\n第二段" }
    func stop() {}
}

extension FinishTests {
    @MainActor
    func testBrowseWhilePausedAndQuitFromDifferentDiary() async throws {
        guard ProcessInfo.processInfo.environment["SOUNDCANVAS_DIR"] != nil else {
            throw XCTSkip("需要独立的测试日记目录")
        }
        let other = try Entry.create(at: Date().addingTimeInterval(-1000))
        defer { try? FileManager.default.removeItem(at: other.audio.deletingLastPathComponent()) }
        try Data().write(to: other.audio)
        try Data("旧日记".utf8).write(to: other.original)
        var terminated = false
        let recorder = Recorder(preloadModel: false) { terminated = true }
        let recording = try Entry.create(at: Date())
        defer { try? FileManager.default.removeItem(at: recording.audio.deletingLastPathComponent()) }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1))
        let capture = try AudioCapture(input: format, destination: recording.audio)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16000))
        buffer.frameLength = 16000
        buffer.floatChannelData![0].update(repeating: 0.15, count: 16000)
        let input = TestInput()
        let session = TestSession()
        recorder.beginRecording(recording, capture: capture, lock: try recording.lock(recording: true),
                                engine: input, session: session)
        recorder.select(other.id)
        XCTAssertEqual(recorder.selected?.id, recording.id)
        recorder.requestQuit()
        XCTAssertEqual(recorder.quitPhase, .confirm)
        recorder.cancelQuit()
        XCTAssertTrue(input.running)
        capture.receive(buffer)
        recorder.captions = Captions(paragraphs: ["第一段"])
        recorder.togglePause()
        XCTAssertFalse(input.running)
        XCTAssertTrue(recorder.canBrowse)
        XCTAssertEqual(recorder.elapsed, 1)
        let levels = recorder.levels
        recorder.select(other.id)
        XCTAssertEqual(recorder.pageState, .idle)
        XCTAssertEqual(recorder.editor.page?.title, "旧日记")
        recorder.checkForUpdates()
        XCTAssertEqual(recorder.entries.filter { $0.id == recording.id }.count, 1)
        XCTAssertFalse(try Entry.list().contains { $0.id == recording.id })
        recorder.togglePause()
        recorder.finish()
        XCTAssertFalse(input.running)
        XCTAssertFalse(input.disconnected)
        recorder.editor.edit()
        recorder.editor.draft += "修改"
        recorder.select(recording.id)
        XCTAssertEqual(recorder.pageState, .paused)
        XCTAssertEqual(recorder.levels, levels)
        XCTAssertEqual(recorder.captions.visible, "第一段")
        recorder.togglePause()
        XCTAssertTrue(input.running)
        capture.receive(buffer)
        recorder.togglePause()
        XCTAssertEqual(recorder.elapsed, 2)
        recorder.select(other.id)
        XCTAssertTrue(recorder.editor.page?.text.contains("修改") == true)
        recorder.editor.edit()
        recorder.editor.draft += "再次保存"
        recorder.requestQuit()
        XCTAssertEqual(recorder.recordingEntry?.id, recording.id)
        XCTAssertEqual(recorder.quitPhase, .confirm)
        recorder.cancelQuit()
        XCTAssertEqual(recorder.selected?.id, other.id)
        XCTAssertEqual(recorder.state, .paused)
        XCTAssertTrue(recorder.editor.dirty)
        recorder.requestQuit()
        recorder.confirmQuit()
        XCTAssertTrue(input.disconnected)
        XCTAssertFalse(terminated)
        for _ in 0..<100 where !terminated { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(terminated)
        XCTAssertEqual(recorder.quitPhase, .approved)
        XCTAssertEqual(recorder.state, .idle)
        XCTAssertNil(recorder.recordingEntry)
        XCTAssertEqual(try AVAudioFile(forReading: recording.audio).length, 32000)
        XCTAssertEqual(try Entry(recording.audio.deletingLastPathComponent()).read(),
                       "# \(recording.started)\n\n![录音](./audio.wav)\n\n第一段\n第二段\n")
        XCTAssertTrue(try Entry(other.audio.deletingLastPathComponent()).read().contains("修改再次保存"))
        XCTAssertTrue(try Entry.list().contains { $0.id == recording.id })
    }

    @MainActor
    func testFailedManuscriptSaveCancelsExitAndKeepsWAV() async throws {
        guard ProcessInfo.processInfo.environment["SOUNDCANVAS_DIR"] != nil else {
            throw XCTSkip("需要独立的测试日记目录")
        }
        let recorder = Recorder(preloadModel: false) { XCTFail("不应退出") }
        let entry = try Entry.create(at: Date())
        defer { try? FileManager.default.removeItem(at: entry.audio.deletingLastPathComponent()) }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1))
        let capture = try AudioCapture(input: format, destination: entry.audio)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1600))
        buffer.frameLength = 1600
        buffer.floatChannelData![0].update(repeating: 0.15, count: 1600)
        recorder.beginRecording(entry, capture: capture, lock: try entry.lock(recording: true),
                                engine: TestInput(), session: TestSession())
        capture.receive(buffer)
        let conflict = try entry.lock()
        defer { try? conflict.close() }
        recorder.requestQuit()
        recorder.confirmQuit()
        for _ in 0..<100 where recorder.quitPhase == .saving { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(recorder.quitPhase, .none)
        XCTAssertEqual(recorder.selected?.status, "audio")
        XCTAssertTrue(recorder.message.contains("文字未保存"))
        XCTAssertEqual(try AVAudioFile(forReading: entry.audio).length, 1600)
        XCTAssertFalse(FileManager.default.fileExists(atPath: entry.original.path))
    }
}
