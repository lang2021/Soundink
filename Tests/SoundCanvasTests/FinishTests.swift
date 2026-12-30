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
        XCTAssertEqual(try AudioReference(fresh.read())?.resolve(from: XCTUnwrap(fresh.current), in: root), fresh.audio)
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
    func testReleasedModelReturnsLargeAllocations() async throws {
        guard ProcessInfo.processInfo.environment["SOUNDCANVAS_DIR"] != nil,
              ProcessInfo.processInfo.environment["MallocLargeCache"] == "0" else {
            throw XCTSkip("Requires isolated storage and the packaged app's pre-main allocator environment")
        }
        let recorder = Recorder(modelIdleDelay: .milliseconds(100))
        let before = IdleModelBudget.footprint
        for _ in 0..<3 {
            _ = try await recorder.recordingModel()
            recorder.scheduleModelRelease()
            for _ in 0..<100 where recorder.hasRecordingModel {
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertFalse(recorder.hasRecordingModel)
        }
        let after = IdleModelBudget.footprint
        print("Model release footprint bytes", before, after)
        XCTAssertGreaterThan(before, 0)
        XCTAssertGreaterThan(after, 0)
        XCTAssertLessThan(after, before + 64 * 1024 * 1024)
        await recorder.unloadModel()
    }

    func testIdleBudgetAdaptsWithoutExtendingConfiguredDelay() {
        XCTAssertEqual(IdleModelBudget.retention(maximum: .seconds(60), footprint: 200_000_000, pressured: false), .seconds(60))
        XCTAssertEqual(IdleModelBudget.retention(maximum: .seconds(60), footprint: 300_000_000, pressured: false), .seconds(5))
        XCTAssertEqual(IdleModelBudget.retention(maximum: .milliseconds(100), footprint: 300_000_000, pressured: false), .milliseconds(100))
        XCTAssertEqual(IdleModelBudget.retention(maximum: .seconds(60), footprint: 0, pressured: true), .zero)
    }

    @MainActor
    func testModelLoadsOnDemandAndReleasesAfterIdle() async throws {
        guard ProcessInfo.processInfo.environment["SOUNDCANVAS_DIR"] != nil else {
            throw XCTSkip("Requires isolated note storage")
        }
        let recorder = Recorder(modelIdleDelay: .milliseconds(100))
        XCTAssertFalse(recorder.hasRecordingModel)
        weak var model: WhisperModel?
        do {
            let first = try await recorder.recordingModel()
            model = first
            async let requestA = recorder.recordingModel()
            async let requestB = recorder.recordingModel()
            let (second, third) = try await (requestA, requestB)
            XCTAssertTrue(second === third)
            XCTAssertTrue(first === second)
        }
        recorder.state = .paused
        recorder.memoryPressureChanged(true)
        try await Task.sleep(for: .milliseconds(160))
        XCTAssertNotNil(model)
        recorder.memoryPressureChanged(false)
        recorder.state = .idle
        recorder.scheduleModelRelease()
        try await Task.sleep(for: .milliseconds(160))
        XCTAssertNil(model)
        XCTAssertFalse(recorder.hasRecordingModel)

        _ = try await recorder.recordingModel()
        recorder.scheduleModelRelease()
        recorder.state = .requesting
        _ = try await recorder.recordingModel()
        try await Task.sleep(for: .milliseconds(160))
        XCTAssertTrue(recorder.hasRecordingModel)
        recorder.state = .idle
        recorder.memoryPressureChanged(true)
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertFalse(recorder.hasRecordingModel)
        await recorder.unloadModel()
        XCTAssertFalse(recorder.hasRecordingModel)
    }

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
        let recorder = Recorder(modelIdleDelay: .zero) { terminated = true }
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
        XCTAssertFalse(recorder.canTrash(recording))
        XCTAssertTrue(recorder.canTrash(other))
        recorder.requestRemoval(recording)
        XCTAssertNil(recorder.removal)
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
        let recorder = Recorder(modelIdleDelay: .zero) { XCTFail("不应退出") }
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

extension FinishTests {
    @MainActor
    private func finishSample(_ entry: Entry, recorder: Recorder, to note: DocumentSheet? = nil,
                              silence: Bool = false) async throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1))
        let capture = try AudioCapture(input: format, destination: entry.audio)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16000))
        buffer.frameLength = 16000
        buffer.floatChannelData![0].update(repeating: silence ? 0 : 0.15, count: 16000)
        recorder.beginRecording(entry, capture: capture, lock: try entry.lock(recording: true),
                                engine: TestInput(), session: silence ? nil : TestSession(), appendingTo: note)
        if let note {
            recorder.togglePause()
            XCTAssertFalse(recorder.canTrash(note.entry))
            let parent = NoteDirectory.parent(of: note.entry)
            if !parent.isEmpty {
                XCTAssertTrue(recorder.library.folders.contains(parent))
                XCTAssertFalse(recorder.canTrashFolder(parent))
                XCTAssertFalse(recorder.canTrashFolder((parent as NSString).deletingLastPathComponent))
                recorder.requestFolderRemoval(parent)
                XCTAssertNil(recorder.removal)
            }
            recorder.togglePause()
        }
        capture.receive(buffer)
        recorder.finish()
        for _ in 0..<500 where recorder.state != .idle { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(recorder.state, .idle)
    }

    @MainActor
    func testFolderRemovalBlockedDuringPausedAppend() async throws {
        guard NoteFolder.override != nil else { throw XCTSkip("需要隔离目录") }
        let box = UUID().uuidString
        let folder = Entry.root.appending(path: box)
        let nested = folder.appending(path: "子目录")
        try Entry.files.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? Entry.files.removeItem(at: folder) }
        try Data("正文".utf8).write(to: nested.appending(path: "稿件.md"))
        let recorder = Recorder(modelIdleDelay: .zero)
        recorder.select(box + "/子目录/稿件.md")
        let doc = try XCTUnwrap(recorder.editor.document)
        XCTAssertTrue(recorder.canTrashFolder(box))
        let take = try Entry.createTake(at: Date(), for: doc.entry)
        try await finishSample(take, recorder: recorder, to: doc)
        XCTAssertTrue(recorder.canTrashFolder(box))
        XCTAssertTrue(recorder.canTrashFolder(box + "/子目录"))
    }

    @MainActor
    func testMultipleTakesKeepOneNoteAndEditableHistory() async throws {
        guard NoteFolder.override != nil else { throw XCTSkip("需要隔离目录") }
        let recorder = Recorder(modelIdleDelay: .zero)
        recorder.chooseRecordingDestination()
        XCTAssertEqual(recorder.prompt, .destination)
        XCTAssertNil(recorder.recordingEntry)
        recorder.prompt = nil
        let first = try Entry.create(at: Date())
        defer { try? Entry.files.removeItem(at: first.audio.deletingLastPathComponent()) }
        try await finishSample(first, recorder: recorder)
        var expected = [JournalEditor.Attachment.available(first.audio)]
        let raw = try XCTUnwrap(recorder.selected).read(raw: true)
        for i in 1...2 {
            let target = try XCTUnwrap(recorder.editor.document)
            let next = try Entry.createTake(at: Date().addingTimeInterval(Double(i)), for: target.entry)
            try await finishSample(next, recorder: recorder, to: target)
            XCTAssertEqual(recorder.selected?.id, first.id)
            XCTAssertFalse(recorder.entries.contains { $0.id == next.id })
            expected.append(.available(next.audio))
            XCTAssertEqual(recorder.editor.attachments, expected, recorder.message)
        }
        let page = try XCTUnwrap(recorder.editor.page)
        XCTAssertFalse(page.text.contains("audio.wav"))
        XCTAssertEqual(page.text.components(separatedBy: "第一段").count, 4)
        let last = (page.original as NSString).range(of: "第二段", options: .backwards)
        let visible = page.mappedSelection(last, toSource: false)
        XCTAssertEqual((page.text as NSString).substring(with: visible), "第二段")
        XCTAssertEqual(page.mappedSelection(visible, toSource: true), last)
        recorder.editor.edit()
        recorder.editor.draft += "补写"
        XCTAssertTrue(recorder.saveEdits())
        XCTAssertEqual(recorder.editor.attachments, expected)
        let doc = try XCTUnwrap(recorder.editor.document)
        XCTAssertEqual(try doc.entry.read(raw: true), raw)
        let exported = Entry.root.appending(path: "副本.md")
        let relocated = AudioReference.relocated(doc.text, from: doc.base.id, to: exported)
        let urls = AudioReference.all(in: relocated).compactMap { $0.resolve(from: exported, in: Entry.root) }
        XCTAssertEqual(urls.map(JournalEditor.Attachment.available), expected)
        XCTAssertFalse(JournalOutput.plain(doc.text).contains("audio.wav"))
        let revision = doc.versions[1]
        try doc.entry.revise(revision.read(), basedOn: doc.base, restoring: true, source: revision.id)
        recorder.refresh(first.id)
        XCTAssertEqual(recorder.editor.attachments, Array(expected.prefix(2)))
    }

    @MainActor
    func testSilentRecordingFallsBackToEditableNoteAndFailedAppendKeepsText() async throws {
        guard NoteFolder.override != nil else { throw XCTSkip("需要隔离目录") }
        let recorder = Recorder(modelIdleDelay: .zero)
        let first = try Entry.create(at: Date())
        defer { try? Entry.files.removeItem(at: first.audio.deletingLastPathComponent()) }
        try await finishSample(first, recorder: recorder, silence: true)
        XCTAssertEqual(recorder.prompt, .failedNew)
        XCTAssertTrue(recorder.message.isEmpty)
        XCTAssertEqual(recorder.editor.displayedText, "")
        XCTAssertEqual(recorder.editor.attachments, [])
        XCTAssertTrue(Entry.files.fileExists(atPath: first.audio.path))
        recorder.prompt = nil
        recorder.editor.edit()
        recorder.editor.draft = "可以正常写字"
        XCTAssertTrue(recorder.saveEdits())
        let target = try XCTUnwrap(recorder.editor.document)
        let next = try Entry.createTake(at: Date(), for: target.entry)
        try await finishSample(next, recorder: recorder, to: target, silence: true)
        XCTAssertEqual(recorder.prompt, .failedAppend)
        XCTAssertEqual(recorder.editor.displayedText, "可以正常写字")
        XCTAssertEqual(recorder.editor.attachments, [])
        XCTAssertEqual(recorder.editor.document?.versions.count, target.versions.count)
        XCTAssertTrue(Entry.files.fileExists(atPath: next.audio.path))
        recorder.prompt = nil
        let take = try Entry.createTake(at: Date(), for: target.entry)
        try await finishSample(take, recorder: recorder, to: target)
        XCTAssertEqual(recorder.editor.attachments, [.available(take.audio)])
    }
}
