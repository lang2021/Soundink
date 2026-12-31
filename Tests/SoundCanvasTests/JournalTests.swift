import XCTest
@testable import SoundCanvas

final class JournalTests: XCTestCase {
    private let stamp = "2026年12月26日 星期六 10:25:31"

    func testReadOnlyLayoutPreservesSource() {
        let original = "# \(stamp)\n\n上午的记录。下午见到朋友。\n"
        let page = JournalPage(markdown: original, started: stamp)
        XCTAssertEqual(page.title, "上午的记录。")
        XCTAssertEqual(page.summary, "下午见到朋友。")
        XCTAssertFalse(page.text.contains(stamp))
        XCTAssertEqual(page.markdown(for: page.text), original)
        XCTAssertEqual(page.markdown(for: page.text + "最后一字"), original + "最后一字")
        XCTAssertEqual(page.markdown(for: "新标题\n下午见到朋友。\n"), "# \(stamp)\n\n# 新标题\n下午见到朋友。\n")
    }

    func testLongUnpunctuatedRecordingIsNotAllHeading() {
        let text = String(repeating: "这篇录音没有标点", count: 100)
        let page = JournalPage(markdown: text, started: stamp)
        XCTAssertFalse(page.showsHeading)
        XCTAssertEqual(page.text, text)
        XCTAssertTrue(page.summary.hasPrefix("这篇"))
        XCTAssertEqual(page.markdown(for: text + "字"), text + "字")
    }

    func testTitleLookupKeepsLateRecordingDetectionInFullPreview() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "Long.md")
        let source = "# Shared title\n\n" + String(repeating: "x", count: 9000) + "\n\n" + AudioReference.recording
        try source.write(to: file, atomically: true, encoding: .utf8)
        let entry = try Entry.openedMarkdown(file)
        let preview = JournalPreview(entry)
        XCTAssertTrue(preview.hasRecording)
        XCTAssertEqual(JournalPreview.title(for: entry), preview.title)
        XCTAssertEqual(preview.title, "Shared title")
    }

    func testMixedAndCustomTitles() {
        let english = JournalPage(markdown: "The 3.5 mile walk. It was sunny.", started: stamp)
        XCTAssertEqual(english.title, "The 3.5 mile walk.")
        XCTAssertEqual(english.summary, "It was sunny.")
        let source = "# \(stamp)\n\n# 早安！你好\n\n中文 **Markdown** 😺\n"
        let page = JournalPage(markdown: source, started: stamp)
        XCTAssertEqual(page.title, "早安！你好")
        XCTAssertEqual(page.summary, "中文 **Markdown** 😺")
        XCTAssertEqual(page.markdown(for: page.text + "字"), source + "字")
    }

    private func fixture(_ root: URL, _ id: String) throws -> Entry {
        let folder = root.appending(path: id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(stamp.utf8).write(to: folder.appending(path: "started"))
        try Data("audio-\(id)".utf8).write(to: folder.appending(path: "audio.wav"))
        try Data("# \(stamp)\n\n# 同名\n\n\(id) 的正文".utf8).write(to: folder.appending(path: "original.md"))
        return try Entry(folder)
    }

    @MainActor
    func testDuplicateTitlesSwitchCancelSaveAndReopen() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let a = try fixture(root, "A")
        let b = try fixture(root, "B")
        let editor = JournalEditor()
        try editor.open(a)
        editor.edit()
        editor.draft += "丢弃"
        editor.cancel()
        XCTAssertEqual(try Entry(root.appending(path: "A")).revisions().count, 1)
        editor.edit()
        editor.draft = "标题修改\n\n最后一字舟"
        XCTAssertThrowsError(try editor.open(b))
        try editor.save()
        try editor.open(b)
        XCTAssertEqual(editor.page?.title, "同名")
        let refreshed = try Entry(root.appending(path: "A"))
        try editor.open(refreshed)
        XCTAssertEqual(editor.page?.title, "标题修改")
        XCTAssertTrue(editor.page!.text.hasSuffix("舟"))
        XCTAssertEqual(refreshed.id, a.id)
        XCTAssertEqual(try String(contentsOf: refreshed.audio, encoding: .utf8), "audio-A")
        XCTAssertEqual(try refreshed.read(raw: true), try a.read(raw: true))
        XCTAssertEqual(try refreshed.revisions().count, 2)
        XCTAssertEqual(JournalPreview(refreshed).detail, "最后一字舟")
        try editor.open(refreshed, raw: true)
        editor.edit()
        XCTAssertFalse(editor.editing)
        XCTAssertEqual(editor.page?.original, try a.read(raw: true))
    }

    @MainActor
    func testFailedWriteKeepsDraftAndBlocksSwitch() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let a = try fixture(root, "A")
        let editor = JournalEditor()
        try editor.open(a)
        editor.edit()
        editor.draft += "未写入"
        try Data().write(to: root.appending(path: "A/history"))
        XCTAssertThrowsError(try editor.save())
        XCTAssertTrue(editor.editing)
        XCTAssertTrue(editor.draft.hasSuffix("未写入"))
        XCTAssertThrowsError(try editor.open(nil))
        XCTAssertEqual(editor.document?.entry.id, "A")
    }
}

extension JournalTests {
    @MainActor
    func testAudioReferenceHistoryRestoreAndMissingWAV() throws {
        let library = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: library) }
        let recording = try fixture(library, "录音 文件夹")
        let source = "# \(stamp)\n\n![录音](./audio.wav)\n\n# 会议🌊\n\n第一句"
        try Data(source.utf8).write(to: recording.original)
        let editor = JournalEditor()
        try editor.open(recording, root: library)
        XCTAssertEqual(editor.attachment, .available(recording.audio))
        XCTAssertEqual(editor.displayedText, "会议🌊\n\n第一句")
        XCTAssertEqual(editor.snapshot, source)
        XCTAssertFalse(JournalOutput.plain(source).contains("录音"))
        XCTAssertEqual(JournalPreview(recording).title, "会议🌊")
        let selection = (source as NSString).range(of: "会议🌊")
        let visible = try XCTUnwrap(editor.page?.mappedSelection(selection, toSource: false))
        XCTAssertEqual(visible, NSRange(location: 0, length: 4))
        XCTAssertEqual(editor.page?.mappedSelection(visible, toSource: true), selection)
        editor.edit()
        editor.draft += "，已修改"
        try editor.save()
        let changed = try XCTUnwrap(Entry.list(in: library).first)
        XCTAssertEqual(try AudioReference(changed.read())?.resolve(from: XCTUnwrap(changed.current), in: library), recording.audio)
        XCTAssertEqual(try changed.read(raw: true), source)
        try editor.open(changed, root: library)
        XCTAssertEqual(editor.attachment, .available(recording.audio))
        editor.toggleSource()
        editor.edit()
        editor.draft = AudioReference.stripped(editor.draft)
        try editor.save()
        let removed = try XCTUnwrap(Entry.list(in: library).first)
        try editor.open(removed, root: library)
        XCTAssertEqual(editor.attachment, .none)
        XCTAssertTrue(FileManager.default.fileExists(atPath: recording.audio.path))
        let original = try XCTUnwrap(removed.revisions().first)
        try removed.revise(original.read(), basedOn: removed.document().base, restoring: true, source: original.id)
        let restored = try XCTUnwrap(Entry.list(in: library).first)
        try editor.open(restored, root: library)
        XCTAssertEqual(editor.attachment, .available(recording.audio))
        try FileManager.default.removeItem(at: recording.audio)
        let entries = try Entry.list(in: library)
        XCTAssertEqual(entries.map(\.id), [recording.id])
        try editor.open(entries.first, root: library)
        XCTAssertEqual(editor.attachment, .unavailable)
        XCTAssertTrue(editor.snapshot?.contains("第一句") == true)
    }

    @MainActor
    func testLooseNoteAudioRelativeAbsoluteAndBoundary() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = root.appending(path: "资料")
        let entry = try fixture(library, "采访 01")
        let file = library.appending(path: "摘要.md")
        let text = "# 摘要\n\n![现场](<采访 01/audio.wav>)\n\n正文"
        try Data(text.utf8).write(to: file)
        let editor = JournalEditor()
        try editor.open(entry, root: library)
        XCTAssertEqual(editor.attachment, .available(entry.audio))
        let loose = try XCTUnwrap(Entry.list(in: library).first { $0.status == "markdown" })
        try editor.open(loose, root: library)
        XCTAssertEqual(editor.attachment, .available(entry.audio))
        XCTAssertEqual(editor.displayedText, "# 摘要\n\n正文")
        editor.edit()
        editor.draft += "。"
        try editor.save()
        let saved = try XCTUnwrap(Entry.list(in: library).first { $0.id == loose.id })
        XCTAssertEqual(try saved.read(), text + "。")
        let backup = try XCTUnwrap(saved.revisions().first)
        XCTAssertEqual(try AudioReference(backup.read())?.resolve(from: backup.id, in: library), entry.audio)
        try saved.revise(backup.read(), basedOn: saved.document().base, restoring: true, source: backup.id)
        XCTAssertEqual(try saved.read(), text)
        try editor.open(saved, root: library)
        XCTAssertEqual(editor.attachment, .available(entry.audio))
        let export = root.appending(path: "export.md")
        let exported = AudioReference.relocated(text, from: file, to: export)
        XCTAssertEqual(AudioReference(exported)?.resolve(from: export, in: library), entry.audio)
        for path in [entry.audio.path, entry.audio.absoluteString, "采访%2001/audio.wav"] {
            XCTAssertEqual(AudioReference("![](\(path))")?.resolve(from: file, in: library), entry.audio)
        }
        let outside = root.appending(path: "outside.wav")
        try Data().write(to: outside)
        try FileManager.default.createSymbolicLink(at: library.appending(path: "link.wav"), withDestinationURL: outside)
        for path in ["../outside.wav", outside.absoluteString, "link.wav", "https://example.org/s.wav", "absent.wav"] {
            let link = try XCTUnwrap(AudioReference("![录音](\(path))"))
            XCTAssertNil(link.resolve(from: file, in: library))
        }
        for input in ["~~~md\n![录音](./audio.wav)\n~~~", "    ![](a.wav)", "![图](a.png)", "![)](", "文中 ![](a.wav)"] {
            XCTAssertNil(AudioReference(input))
        }
    }

    func testRecordingOnlyUsesChosenFolder() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let chosen = root.appending(path: "笔记")
        XCTAssertThrowsError(try Entry.create(at: Date(), in: chosen, template: ""))
        XCTAssertFalse(FileManager.default.fileExists(atPath: chosen.path))
        try FileManager.default.createDirectory(at: chosen, withIntermediateDirectories: true)
        let entry = try Entry.create(at: Date(), in: chosen, template: "")
        XCTAssertEqual(entry.audio.path, chosen.appending(path: entry.id + "/audio.wav").path)
        XCTAssertEqual(entry.original.deletingLastPathComponent(), entry.audio.deletingLastPathComponent())
        let moved = root.appending(path: "已移动")
        try FileManager.default.moveItem(at: chosen, to: moved)
        try FileManager.default.createSymbolicLink(at: chosen, withDestinationURL: moved)
        XCTAssertThrowsError(try Entry.create(at: Date(), in: chosen, template: ""))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: moved.path), [entry.id])
    }
}
