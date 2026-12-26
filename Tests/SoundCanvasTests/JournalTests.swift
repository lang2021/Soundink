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
