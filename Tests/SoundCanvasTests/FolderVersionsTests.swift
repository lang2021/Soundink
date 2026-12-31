import XCTest
@testable import SoundCanvas

final class FolderVersionsTests: XCTestCase {
    override func setUpWithError() throws {
        guard NoteFolder.override != nil else { throw XCTSkip("Requires isolated history storage") }
    }
    func fixture() throws -> URL {
        let folder = Entry.files.temporaryDirectory.appending(path: UUID().uuidString).resolvingSymlinksInPath()
        try Entry.files.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.resolvingSymlinksInPath()
    }
    func write(_ value: String, _ name: String, in folder: URL) throws -> URL {
        let file = folder.appending(path: name)
        try Entry.files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(value.utf8).write(to: file, options: .atomic)
        return file
    }
    func start(_ folder: URL) throws -> FolderVersions.Library {
        try FolderVersions.enable(true, in: folder)
        return try FolderVersions.initialize(folder)
    }
    func capture(_ folder: URL) throws -> FolderVersions.Capture { try FolderVersions.capture(folder, ignoring: NoteFolder.defaultIgnored) }
    func status(_ folder: URL) throws -> FolderVersions.Status { try FolderVersions.status(folder, ignoring: NoteFolder.defaultIgnored) }

    func testLibrariesPersistIndependentSwitchesAndKeepAutomaticHistory() throws {
        let a = try fixture(), b = try fixture(); defer { try? Entry.files.removeItem(at: a); try? Entry.files.removeItem(at: b) }
        let file = try write("first", "note.md", in: a)
        XCTAssertFalse(try FolderVersions.library(a).enabled)
        let library = try start(a)
        XCTAssertTrue(try FolderVersions.library(a).initialized)
        XCTAssertFalse(try FolderVersions.library(b).enabled)
        let entry = try Entry.openedMarkdown(file), base = try XCTUnwrap(entry.revisions().last)
        try entry.revise("second", basedOn: base, expected: "first")
        let head = try FolderVersions.commit(capture(a), message: "First checkpoint")
        try FolderVersions.enable(false, in: a)
        XCTAssertFalse(try FolderVersions.library(a).enabled)
        XCTAssertTrue(try status(a).changes.isEmpty)
        let current = try XCTUnwrap(entry.revisions().last)
        try entry.revise("third", basedOn: current, expected: "second")
        try FolderVersions.enable(true, in: a)
        XCTAssertEqual(try FolderVersions.library(a).id, library.id)
        XCTAssertEqual(try status(a).commits.first?.id, head)
        XCTAssertEqual(try status(a).changes.count, 1)
        XCTAssertTrue(try entry.revisions().map { try $0.read() }.contains("second"))
    }
    func testAutosaveDoesNotCommitAndCapturedEditsStayPending() throws {
        let folder = try fixture(); defer { try? Entry.files.removeItem(at: folder) }
        let file = try write("A", "a.md", in: folder); _ = try start(folder)
        let first = try capture(folder)
        try "B".write(to: file, atomically: true, encoding: .utf8)
        let hash = try FolderVersions.commit(first, message: "Captured A")
        XCTAssertEqual(try status(folder).changes.first?.after, "B")
        XCTAssertEqual(try status(folder).changes.first?.before, "A")
        let second = try FolderVersions.commit(capture(folder), message: "")
        XCTAssertNotEqual(first.library.id, second)
        XCTAssertNotEqual(hash, second)
        XCTAssertTrue(try status(folder).changes.isEmpty)
        XCTAssertThrowsError(try FolderVersions.commit(capture(folder), message: "Empty"))
        XCTAssertEqual(try status(folder).commits.count, 2)
        XCTAssertEqual(try FolderVersions.status(folder, ignoring: [], historyLimit: 1).commits.count, 1)
        XCTAssertEqual(try FolderVersions.status(folder, ignoring: [], historyLimit: 3).commits.count, 2)
        let proposal = try FolderVersions.prepareRestore(XCTUnwrap(first.notes.first), commit: hash, library: first.library)
        try FolderVersions.restore(proposal)
        XCTAssertEqual(try status(folder).changes.first?.after, "A")
        XCTAssertEqual(try status(folder).changes.first?.before, "B")
    }
    func testOnlyLogicalTextAndReferencesEnterGitWithSpecialNames() throws {
        let folder = try fixture(); defer { try? Entry.files.removeItem(at: folder) }
        let text = "[`code`](https://example.com)\n\n![image](assets/photo.png)\n\n| A | B |\n| - | - |\n| 1 | 2 |\n"
        let name = "空 格\t\"🌊\n.md"
        let file = try write(text, name, in: folder)
        let config = try write("user repository sentinel", ".git/config", in: folder)
        _ = try write("image bytes", "assets/photo.png", in: folder)
        _ = try write("WAV bytes", "audio.wav", in: folder)
        _ = try write("secret", ".scratch/settings.json", in: folder)
        _ = try start(folder)
        let snapshot = try capture(folder)
        XCTAssertEqual(snapshot.notes.count, 1)
        XCTAssertEqual(snapshot.notes.first?.path, name)
        let hash = try FolderVersions.commit(snapshot, message: "Special paths")
        let tree = String(decoding: try GitHistory.git(GitHistory.repository(snapshot.library.id), ["ls-tree", "-r", "--name-only", hash]), as: UTF8.self)
        XCTAssertEqual(tree.split(separator: "\n").count, 2)
        XCTAssertFalse(tree.contains("photo") || tree.contains("audio.wav") || tree.contains("config"))
        let proposal = try FolderVersions.prepareRestore(XCTUnwrap(snapshot.notes.first), commit: hash, library: snapshot.library)
        XCTAssertEqual(proposal.text, text)
        XCTAssertEqual(try String(contentsOf: config, encoding: .utf8), "user repository sentinel")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), text)
    }
    func testRestoreAOnlyPreservesBAndConflictingDiskChanges() throws {
        let folder = try fixture(); defer { try? Entry.files.removeItem(at: folder) }
        let a = try write("old A", "a.md", in: folder), b = try write("old B", "b.md", in: folder)
        _ = try start(folder); let snapshot = try capture(folder)
        let hash = try FolderVersions.commit(snapshot, message: "A and B")
        _ = try write("new A", "a.md", in: folder); _ = try write("new B", "b.md", in: folder)
        let note = try XCTUnwrap(snapshot.notes.first { $0.path == "a.md" })
        let proposal = try FolderVersions.prepareRestore(note, commit: hash, library: snapshot.library)
        _ = try write("external A", "a.md", in: folder)
        XCTAssertThrowsError(try FolderVersions.restore(proposal))
        XCTAssertEqual(try String(contentsOf: a, encoding: .utf8), "external A")
        let updated = try FolderVersions.prepareRestore(note, commit: hash, library: snapshot.library)
        try FolderVersions.restore(updated)
        XCTAssertEqual(try String(contentsOf: a, encoding: .utf8), "old A")
        XCTAssertEqual(try String(contentsOf: b, encoding: .utf8), "new B")
        XCTAssertTrue(try Entry.openedMarkdown(a).revisions().map { try $0.read() }.contains("external A"))
        XCTAssertEqual(try status(folder).commits.first?.id, hash)
    }
    func testEmptyManuscriptRestoreIsValid() throws {
        let folder = try fixture(); defer { try? Entry.files.removeItem(at: folder) }
        let file = try write("", "empty.md", in: folder); _ = try start(folder)
        let snapshot = try capture(folder), hash = try FolderVersions.commit(snapshot, message: "Empty note")
        _ = try write("later", "empty.md", in: folder)
        try FolderVersions.restore(FolderVersions.prepareRestore(XCTUnwrap(snapshot.notes.first), commit: hash, library: snapshot.library))
        XCTAssertEqual(try Data(contentsOf: file), Data())
        XCTAssertTrue(try Entry.openedMarkdown(file).revisions().map { try $0.read() }.contains("later"))
    }
    func testDeletedNoteRecreationRefusesOccupiedAndEscapingPaths() throws {
        let folder = try fixture(); defer { try? Entry.files.removeItem(at: folder) }
        let file = try write("old", "a.md", in: folder); _ = try start(folder)
        let snapshot = try capture(folder), hash = try FolderVersions.commit(snapshot, message: "Before delete")
        try GitHistory.removing(file) { try Entry.files.removeItem(at: $0) }
        XCTAssertEqual(try status(folder).changes.first?.kind, "deleted")
        let proposal = try FolderVersions.prepareRestore(XCTUnwrap(snapshot.notes.first), commit: hash, library: snapshot.library)
        XCTAssertNil(proposal.entry)
        _ = try write("new unrelated", "a.md", in: folder)
        XCTAssertThrowsError(try FolderVersions.restore(proposal))
        XCTAssertThrowsError(try FolderVersions.restore(proposal, newPath: "../escape.md"))
        try FolderVersions.restore(proposal, newPath: "restored.md")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "new unrelated")
        XCTAssertEqual(try String(contentsOf: folder.appending(path: "restored.md"), encoding: .utf8), "old")
    }
    func testRecordingIsOneCurrentManuscriptAndSourcesStayIntact() throws {
        let folder = try fixture(); defer { try? Entry.files.removeItem(at: folder) }
        let bundle = folder.appending(path: "take")
        _ = try write("2026年12月27日 星期日 17:08:29", "started", in: bundle)
        let original = try write("original", "original.md", in: bundle)
        _ = try write("corrected", "corrected.md", in: bundle)
        let current = bundle.appending(path: "current.md")
        let entry = try Entry(bundle)
        let base = try XCTUnwrap(entry.revisions().last)
        try entry.revise("![录音](audio.wav)\n\ncurrent", basedOn: base)
        let audio = try write("binary audio", "audio.wav", in: bundle)
        _ = try start(folder); let snapshot = try capture(folder)
        XCTAssertEqual(snapshot.notes.count, 1)
        XCTAssertTrue(try XCTUnwrap(snapshot.notes.first).recording)
        let hash = try FolderVersions.commit(snapshot, message: "Recording text")
        _ = try write("later", "current.md", in: bundle)
        try FolderVersions.restore(FolderVersions.prepareRestore(XCTUnwrap(snapshot.notes.first), commit: hash, library: snapshot.library))
        XCTAssertTrue(try String(contentsOf: current, encoding: .utf8).contains("current"))
        XCTAssertEqual(try String(contentsOf: original, encoding: .utf8), "original")
        XCTAssertEqual(try String(contentsOf: audio, encoding: .utf8), "binary audio")
    }
    func testPublicationFailureKeepsLastCommitAndPendingChanges() throws {
        let folder = try fixture(); defer { try? Entry.files.removeItem(at: folder) }
        _ = try write("first", "a.md", in: folder); let library = try start(folder)
        let first = try FolderVersions.commit(capture(folder), message: "First")
        _ = try write("second", "a.md", in: folder)
        let lock = try GitHistory.repository(library.id).appending(path: "refs/heads/libraries/\(library.id)/manual.lock")
        try Data().write(to: lock)
        XCTAssertThrowsError(try FolderVersions.commit(capture(folder), message: "Must fail"))
        try Entry.files.removeItem(at: lock)
        XCTAssertEqual(try status(folder).commits.first?.id, first)
        XCTAssertEqual(try status(folder).changes.first?.after, "second")
        _ = try FolderVersions.commit(capture(folder), message: "Retry")
        XCTAssertEqual(try status(folder).commits.count, 2)
    }
    func testUnreadableTextAndSymlinksDoNotBecomeSilentDeletions() throws {
        let folder = try fixture(), outside = try fixture(); defer { try? Entry.files.removeItem(at: folder); try? Entry.files.removeItem(at: outside) }
        _ = try write("outside", "private.md", in: outside)
        try Entry.files.createSymbolicLink(at: folder.appending(path: "linked"), withDestinationURL: outside)
        let file = folder.appending(path: "bad.md"); try Data([0xff, 0xfe]).write(to: file)
        _ = try start(folder)
        XCTAssertThrowsError(try capture(folder))
        XCTAssertTrue(try status(outside).commits.isEmpty)
        try Entry.files.removeItem(at: file)
        XCTAssertTrue(try capture(folder).notes.isEmpty)
    }
    func testPathAliasesShareLibraryAndNoteIdentity() throws {
        let folder = try fixture(); defer { try? Entry.files.removeItem(at: folder) }
        _ = try write("same file", "same.md", in: folder)
        let library = try start(folder)
        let alias = URL(fileURLWithPath: folder.path.hasPrefix("/private/var/") ? String(folder.path.dropFirst(8)) : "/private" + folder.path)
        XCTAssertEqual(try FolderVersions.library(alias).id, library.id)
        XCTAssertEqual(try capture(alias).notes.map(\.id), try capture(folder).notes.map(\.id))
    }
    func testMovedNoteRestoresAtCurrentPathAndRebasesReferences() throws {
        let folder = try fixture(); defer { try? Entry.files.removeItem(at: folder) }
        let file = try write("![picture](assets/a.png)\n\nold", "a.md", in: folder)
        _ = try write("picture", "assets/a.png", in: folder)
        _ = try start(folder); let snapshot = try capture(folder)
        let hash = try FolderVersions.commit(snapshot, message: "Before move")
        let sub = folder.appending(path: "sub")
        try Entry.files.createDirectory(at: sub, withIntermediateDirectories: true)
        let target = sub.appending(path: "renamed.md")
        try Entry.files.moveItem(at: file, to: target)
        try GitHistory.relocate(from: file, to: target, folder: false)
        try "new".write(to: target, atomically: true, encoding: .utf8)
        let proposal = try FolderVersions.prepareRestore(XCTUnwrap(snapshot.notes.first), commit: hash, library: snapshot.library)
        XCTAssertEqual(proposal.entry?.original.path, target.path)
        try FolderVersions.restore(proposal)
        let text = try String(contentsOf: target, encoding: .utf8)
        XCTAssertTrue(text.contains("old"))
        XCTAssertTrue(text.contains("../assets/a.png"))
        XCTAssertFalse(Entry.files.fileExists(atPath: file.path))
    }
    func testDeletingAllNotesIsACommitAndEarlierVersionCanBeRead() throws {
        let folder = try fixture(); defer { try? Entry.files.removeItem(at: folder) }
        let file = try write("keep in history", "a.md", in: folder)
        _ = try start(folder); let first = try capture(folder)
        let old = try FolderVersions.commit(first, message: "Before delete")
        try Entry.files.removeItem(at: file)
        let empty = try capture(folder)
        let deleted = try FolderVersions.commit(empty, message: "Deleted note")
        XCTAssertTrue(try FolderVersions.notes(in: deleted, library: first.library).isEmpty)
        XCTAssertEqual(try status(folder).commits.first?.count, 1)
        XCTAssertEqual(try FolderVersions.prepareRestore(XCTUnwrap(first.notes.first), commit: old, library: first.library).text, "keep in history")
    }
    @MainActor func testModelRejectsOldLibraryResultsAndKeepsFailedCommitDraft() async throws {
        let a = try fixture(), b = try fixture(); defer { try? Entry.files.removeItem(at: a); try? Entry.files.removeItem(at: b) }
        _ = try write("a", "a.md", in: a); _ = try start(a)
        _ = try write("b", "b.md", in: b)
        let model = FolderVersionModel()
        let original = Task { await model.refresh(root: a, ignoring: []) }
        while model.info.root != FolderVersions.canonical(a).path { await Task.yield() }
        await model.refresh(root: b, ignoring: [])
        await original.value
        XCTAssertEqual(model.info.root, FolderVersions.canonical(b).path)
        XCTAssertFalse(model.info.enabled)
        await model.refresh(root: a, ignoring: [])
        XCTAssertTrue(model.info.enabled)
        model.message = "Keep this message"
        model.commit(flush: { false })
        XCTAssertEqual(model.message, "Keep this message")
        await model.refresh(root: b, ignoring: [])
        XCTAssertFalse(model.info.enabled)
        XCTAssertTrue(model.changes.isEmpty)
        XCTAssertEqual(model.info.root, b.path)
    }
}
