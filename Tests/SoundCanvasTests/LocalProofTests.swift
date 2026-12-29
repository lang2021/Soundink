import XCTest
@testable import SoundCanvas

final class LocalProofTests: XCTestCase {
    func testTermsAndRetention() throws {
        var d = PersonalDictionary()
        let word = PersonalTerm(term: "工作树", aliases: ["工作术"], context: ["Git"])
        try d.put(word)
        XCTAssertThrowsError(try d.put(PersonalTerm(term: "工作术")))
        XCTAssertThrowsError(try d.put(PersonalTerm(term: " ")))
        d.record(Array(repeating: ProofChange(offset: 0, original: "之前", suggestion: "之后", reason: ""), count: 120))
        XCTAssertEqual(d.history.count, 100)
        d.remember = false
        d.history = []
        d.record([ProofChange(offset: 0, original: "之前", suggestion: "之后", reason: "")])
        XCTAssertTrue(d.history.isEmpty)
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try d.save(to: file)
        XCTAssertEqual(try PersonalDictionary.load(from: file), d)
    }

    func testImportAndLearn() throws {
        let minimal = Data(#"{"term":"Git"}"#.utf8)
        let term = try JSONDecoder().decode(PersonalTerm.self, from: minimal)
        XCTAssertTrue(term.enabled)
        XCTAssertTrue(term.aliases.isEmpty)
        let change = Correction(date: Date(), before: "工作术", after: "工作树")
        XCTAssertEqual(change.draft.aliases, ["工作术"])
        XCTAssertEqual(change.draft.term, "工作树")
    }

    func testOffsetsAndStaleText() throws {
        let prefix = "# 🧑🏻‍💻\r\n![录音](./audio.wav)\n"
        let change = ProofChange(offset: prefix.unicodeScalars.count, original: "工作术", suggestion: "工作树", reason: "")
        XCTAssertEqual(try ProofResult.applying([change], to: prefix + "工作术\n"), prefix + "工作树\n")
        XCTAssertThrowsError(try ProofResult.applying([change], to: prefix + "外部更新"))
        XCTAssertThrowsError(try ProofResult.applying([change,change], to: prefix + "工作术"))
    }

    @MainActor func testConfirmAndProtectConflict() throws {
        guard NoteFolder.override != nil else { throw XCTSkip("Requires isolated notes") }
        let dir = Entry.root.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data("今天".utf8).write(to: dir.appending(path: "started"))
        let file = dir.appending(path: "original.md")
        try Data("工作术".utf8).write(to: file)
        let recorder = Recorder(modelIdleDelay: .zero)
        recorder.selected = try Entry(dir)
        let change = ProofChange(offset: 0, original: "工作术", suggestion: "工作树", reason: "")
        let suggestion = ProofReview(document: try XCTUnwrap(recorder.editor.document),
                                     result: ProofResult(items: [change], blocked: 0))
        recorder.review = suggestion
        let count = recorder.dictionary.history.count
        try Data("其他程序修改".utf8).write(to: file)
        XCTAssertThrowsError(try recorder.accept(suggestion, selectedIDs: [0]))
        XCTAssertEqual(recorder.dictionary.history.count, count)
        try Data("工作术".utf8).write(to: file)
        try recorder.accept(suggestion, selectedIDs: [0])
        XCTAssertEqual(try Entry(dir).read(), "工作树")
        XCTAssertEqual(try Entry(dir).read(raw: true), "工作术")
        XCTAssertEqual(try PersonalDictionary.load().history.first?.after, "工作树")
        XCTAssertThrowsError(try recorder.accept(suggestion, selectedIDs: [0]))
        recorder.addTerm("示例")
        XCTAssertEqual(recorder.termEditor?.aliases, ["示例"])
    }

    func testInstalledModel() throws {
        guard let script = ProcessInfo.processInfo.environment["SOUNDINK_TEST_REFINER"] else {
            throw XCTSkip("Local model integration runs on the deployment Mac")
        }
        let prefix = "# 不改标题\n\n旧段工作术\n\n![录音](./audio.wav)\n\n"
        let text = prefix + "我在 Git 里面创建了工作术\n"
        let result = try LocalProof().run(text, start: prefix.unicodeScalars.count,
                                          words: [PersonalTerm(term: "工作树", aliases: ["工作术"])],
                                          script: URL(fileURLWithPath: script))
        let next = try ProofResult.applying(result.items, to: text)
        XCTAssertTrue(next.hasPrefix(prefix))
        XCTAssertTrue(next.contains("工作树"))
    }
}
