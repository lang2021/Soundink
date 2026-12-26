import XCTest
@testable import SoundCanvas

final class RevisionTests: XCTestCase {
    func testHistoryAndRestore() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("今天".utf8).write(to: folder.appending(path: "started"))
        try Data("原稿".utf8).write(to: folder.appending(path: "original.md"))
        try Data("校对".utf8).write(to: folder.appending(path: "corrected.md"))
        let entry = try Entry(folder)
        let base = try XCTUnwrap(entry.revisions().last)
        try entry.revise("修改一", basedOn: base)
        XCTAssertThrowsError(try entry.revise("冲突", basedOn: base))
        let next = try XCTUnwrap(Entry(folder).revisions().last)
        try entry.revise("修改二", basedOn: next)
        let reopened = try Entry(folder)
        XCTAssertEqual(try reopened.read(), "修改二")
        XCTAssertEqual(try reopened.read(raw: true), "原稿")
        let current = try XCTUnwrap(reopened.revisions().last)
        try reopened.revise(next.read(), basedOn: current, restoring: true)
        let restored = try Entry(folder)
        XCTAssertEqual(try restored.read(), "修改一")
        XCTAssertEqual(try restored.revisions().map { try $0.read() }, ["原稿", "校对", "修改一", "修改二", "修改一"])
        XCTAssertEqual(try base.read(), "校对")
    }
}
