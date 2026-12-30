import XCTest
@testable import SoundCanvas

final class GitHistoryTests: XCTestCase {
    override func setUpWithError() throws {
        guard NoteFolder.override != nil else { throw XCTSkip("Requires isolated history storage") }
    }
    func fixture() throws -> URL {
        let folder=Entry.files.temporaryDirectory.appending(path:UUID().uuidString)
        try Entry.files.createDirectory(at:folder,withIntermediateDirectories:true)
        return folder
    }
    func testLooseMigrationKeepsEveryByteAndIsIdempotent() throws {
        let folder=try fixture();defer {try? Entry.files.removeItem(at:folder)}
        let file=folder.appending(path:"note.md"),legacy=folder.appending(path:".soundcanvas-history/note.md")
        let current=Data("# Current\n\nunchanged\n".utf8)
        try current.write(to:file);try Entry.files.createDirectory(at:legacy,withIntermediateDirectories:true)
        let first=Data("first\r\n".utf8),second=Data("![image](../../image.png)\n\n第二版🌊\n".utf8)
        try first.write(to:legacy.appending(path:"01.md"));try second.write(to:legacy.appending(path:"02.md"))
        let entry=try Entry.openedMarkdown(file),versions=try entry.revisions()
        XCTAssertEqual(try versions.map {try $0.read()},["first\r\n","![image](image.png)\n\n第二版🌊\n",String(decoding:current,as:UTF8.self)])
        XCTAssertEqual(try Data(contentsOf:file),current)
        XCTAssertFalse(Entry.files.fileExists(atPath:legacy.path))
        XCTAssertFalse(Entry.files.fileExists(atPath:folder.appending(path:".git").path))
        XCTAssertFalse(GitHistory.root.pathComponents.starts(with:folder.pathComponents))
        XCTAssertEqual(try Entry.openedMarkdown(file).revisions().map(\.id),versions.map(\.id))
        try GitHistory.locked { catalog in
            let record=try XCTUnwrap(catalog.records.first {$0.path==file.path})
            let migrated=record.snapshots.filter {$0.legacy != nil}
            XCTAssertEqual(migrated.count,2)
            for (version,expected) in zip(migrated,[first,second]) {
                XCTAssertEqual(try GitHistory.git(GitHistory.repository(record.id),["show",version.commit+":legacy.md"]),expected)
            }
        }
        try GitHistory.compact(in:folder)
        XCTAssertEqual(try versions[1].read(),"![image](image.png)\n\n第二版🌊\n")
    }
    func testRecordingMigrationPreservesSourcesAndLatestWorkingCopy() throws {
        let folder=try fixture();defer {try? Entry.files.removeItem(at:folder)}
        try Data("today".utf8).write(to:folder.appending(path:"started"))
        let original=folder.appending(path:"original.md"),corrected=folder.appending(path:"corrected.md")
        try Data("original".utf8).write(to:original);try Data("proofread".utf8).write(to:corrected)
        let legacy=folder.appending(path:"history")
        try Entry.files.createDirectory(at:legacy,withIntermediateDirectories:false)
        try Data("![录音](../audio.wav)\n\nfirst".utf8).write(to:legacy.appending(path:"00000002_2026-12-22_10-00-00_编辑.md"))
        try Data("![录音](../audio.wav)\n\nlatest".utf8).write(to:legacy.appending(path:"00000003_2026-12-22_11-00-00_编辑.md"))
        let entry=try Entry(folder),versions=try entry.revisions()
        XCTAssertEqual(try versions.map {try $0.read()},["original","proofread","![录音](audio.wav)\n\nfirst","![录音](audio.wav)\n\nlatest"])
        XCTAssertEqual(try entry.read(),"![录音](audio.wav)\n\nlatest")
        XCTAssertEqual(try entry.read(raw:true),"original")
        XCTAssertEqual(try String(contentsOf:corrected,encoding:.utf8),"proofread")
        XCTAssertFalse(Entry.files.fileExists(atPath:legacy.path))
        XCTAssertTrue(versions[2].label.contains("2026-12-22 10:00:00"))
        XCTAssertEqual(try Entry(folder).revisions().count,4)
    }
    func testInterruptedImportRetainsOldCopiesAndResumesWithoutDuplicates() throws {
        let folder=try fixture();defer {try? Entry.files.removeItem(at:folder)}
        let note=folder.appending(path:"note.md"),legacy=folder.appending(path:".soundcanvas-history/note.md")
        try Data("current".utf8).write(to:note)
        try Entry.files.createDirectory(at:legacy,withIntermediateDirectories:true)
        try Data("old".utf8).write(to:legacy.appending(path:"01.md"))
        let bad=legacy.appending(path:"02.md");try Data([0xff,0xfe]).write(to:bad)
        XCTAssertThrowsError(try GitHistory.migrate(note:note,legacy:legacy,recording:false))
        XCTAssertEqual(try Data(contentsOf:legacy.appending(path:"01.md")),Data("old".utf8))
        XCTAssertEqual(try Data(contentsOf:bad),Data([0xff,0xfe]))
        XCTAssertEqual(try String(contentsOf:note,encoding:.utf8),"current")
        try Data("second".utf8).write(to:bad)
        try GitHistory.migrate(note:note,legacy:legacy,recording:false)
        XCTAssertEqual(try Entry.openedMarkdown(note).revisions().map {try $0.read()},["old","second","current"])
    }
    @MainActor func testAutosaveCoalescesButClosedSessionsKeepImmutableHistory() throws {
        let folder=try fixture();defer {try? Entry.files.removeItem(at:folder)}
        let file=folder.appending(path:"note.md");try Data("A".utf8).write(to:file)
        let editor=JournalEditor();try editor.open(Entry.openedMarkdown(file),root:folder)
        editor.edit();editor.draft="B";try editor.save(keepEditing:true)
        editor.draft="C";try editor.save(keepEditing:true)
        let revisions=try Entry.openedMarkdown(file).revisions()
        XCTAssertEqual(try revisions.map {try $0.read()},["A","C"])
        try editor.save();try editor.open(Entry.openedMarkdown(file),root:folder)
        editor.edit();editor.draft="D";try editor.save()
        XCTAssertEqual(try revisions.last?.read(),"C")
        XCTAssertEqual(try Entry.openedMarkdown(file).revisions().map {try $0.read()},["A","C","D"])
        XCTAssertFalse(Entry.files.fileExists(atPath:folder.appending(path:".soundcanvas-history").path))
    }
    @MainActor func testCatalogPublishFailureRollsBackFileAndKeepsDraft() throws {
        let folder=try fixture();defer {try? Entry.files.removeItem(at:folder)}
        let file=folder.appending(path:"note.md");try Data("before".utf8).write(to:file)
        let editor=JournalEditor();try editor.open(Entry.openedMarkdown(file),root:folder)
        editor.edit();editor.draft="saved";try editor.save()
        try editor.open(Entry.openedMarkdown(file),root:folder);editor.edit();editor.draft="unsaved"
        let catalog=try Data(contentsOf:GitHistory.root.appending(path:"catalog.json"))
        try Entry.files.setAttributes([.posixPermissions:0o500],ofItemAtPath:GitHistory.root.path)
        defer {try? Entry.files.setAttributes([.posixPermissions:0o700],ofItemAtPath:GitHistory.root.path)}
        XCTAssertThrowsError(try editor.save())
        XCTAssertEqual(try String(contentsOf:file,encoding:.utf8),"saved")
        XCTAssertEqual(try Data(contentsOf:GitHistory.root.appending(path:"catalog.json")),catalog)
        XCTAssertEqual(editor.draft,"unsaved");XCTAssertTrue(editor.dirty)
    }
    func testTrashKeepsGitHistoryAndRecreatedPathStartsFresh() throws {
        let folder=try fixture();defer {try? Entry.files.removeItem(at:folder)}
        let file=folder.appending(path:"note.md");try Data("old".utf8).write(to:file)
        let entry=try Entry.openedMarkdown(file)
        try entry.revise("edited",basedOn:entry.document().base)
        let archived=try XCTUnwrap(Entry.openedMarkdown(file).revisions().first)
        try GitHistory.removing(file) { try Entry.files.moveItem(at:$0,to:folder.appending(path:"trashed.md")) }
        try Data("new".utf8).write(to:file)
        let replacement=try Entry.openedMarkdown(file)
        XCTAssertEqual(try replacement.revisions().count,1)
        try replacement.revise("new edit",basedOn:replacement.document().base)
        XCTAssertEqual(try Entry.openedMarkdown(file).revisions().map {try $0.read()},["new","new edit"])
        XCTAssertEqual(try archived.read(),"old")
    }
    func testBulkMigrationFindsOrphansAndLeavesUnknownFilesAlone() throws {
        let folder=try fixture();defer {try? Entry.files.removeItem(at:folder)}
        let legacy=folder.appending(path:".soundcanvas-history/missing.md")
        try Entry.files.createDirectory(at:legacy,withIntermediateDirectories:true)
        try Data("orphan".utf8).write(to:legacy.appending(path:"01.md"))
        try Data("keep".utf8).write(to:legacy.appending(path:"unknown.bin"))
        XCTAssertEqual(try GitHistory.migrateLibrary(folder),1)
        XCTAssertEqual(try Data(contentsOf:legacy.appending(path:"unknown.bin")),Data("keep".utf8))
        try GitHistory.locked { catalog in
            let record=try XCTUnwrap(catalog.records.first {$0.path==folder.appending(path:"missing.md").path})
            XCTAssertEqual(try GitHistory.stored(XCTUnwrap(record.snapshots.first),in:record),"orphan")
        }
    }
    func testRestoringSameTrashedFileReconnectsItsHistory() throws {
        let folder=try fixture();defer {try? Entry.files.removeItem(at:folder)}
        let file=folder.appending(path:"note.md"),trash=folder.appending(path:"trash.md")
        try Data("before".utf8).write(to:file)
        let entry=try Entry.openedMarkdown(file)
        try entry.revise("after",basedOn:entry.document().base)
        try GitHistory.removing(file) {try Entry.files.moveItem(at:$0,to:trash)}
        try Entry.files.moveItem(at:trash,to:file)
        XCTAssertEqual(try Entry.openedMarkdown(file).revisions().map {try $0.read()},["before","after"])
    }
    func testUnreadableHistoryIsAnErrorRatherThanAnEmptyMigration() throws {
        let folder=try fixture()
        defer {
            try? Entry.files.setAttributes([.posixPermissions:0o700],ofItemAtPath:folder.path)
            try? Entry.files.removeItem(at:folder)
        }
        let file=folder.appending(path:"note.md"),legacy=folder.appending(path:".soundcanvas-history/note.md")
        try Entry.files.createDirectory(at:legacy,withIntermediateDirectories:true)
        try Data("keep".utf8).write(to:legacy.appending(path:"old.md"))
        try Data("current".utf8).write(to:file)
        try Entry.files.setAttributes([.posixPermissions:0o000],ofItemAtPath:folder.path)
        XCTAssertThrowsError(try GitHistory.migrate(note:file,legacy:legacy,recording:false))
        try Entry.files.setAttributes([.posixPermissions:0o700],ofItemAtPath:folder.path)
        XCTAssertEqual(try Data(contentsOf:legacy.appending(path:"old.md")),Data("keep".utf8))
        XCTAssertEqual(try Data(contentsOf:file),Data("current".utf8))
    }
    func testPackedHistoryAvoidsFullCopiesForSimilarLongVersions() throws {
        let folder=try fixture();defer {try? Entry.files.removeItem(at:folder)}
        let storage=folder.deletingLastPathComponent().appending(path:UUID().uuidString).resolvingSymlinksInPath()
        defer {try? Entry.files.removeItem(at:storage)}
        try GitHistory.$storageOverride.withValue(storage) {
        let file=folder.appending(path:"note.md"),legacy=folder.appending(path:".soundcanvas-history/note.md")
        try Entry.files.createDirectory(at:legacy,withIntermediateDirectories:true)
        let body=(0..<2000).map {"Paragraph \($0): a normal long note with repeated structure.\n"}.joined()
        var bytes=0
        for i in 0..<16 {
            let data=Data((body+"\nRevision \(i)\n").utf8);bytes += data.count
            try data.write(to:legacy.appending(path:String(format:"%02d.md",i)))
        }
        try Data((body+"\nCurrent\n").utf8).write(to:file)
        let versions=try Entry.openedMarkdown(file).revisions()
        try GitHistory.compact(in:folder)
        let packed:Int=try GitHistory.locked { catalog in
            let record=try XCTUnwrap(catalog.records.first {$0.path==file.path})
            let repo=try GitHistory.repository(record.id)
            try GitHistory.git(repo,["fsck","--strict","--no-dangling"])
            let files=try XCTUnwrap(Entry.files.enumerator(at:repo,includingPropertiesForKeys:[.fileSizeKey]))
            return files.compactMap {$0 as? URL}.reduce(0) {$0+((try? $1.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0)}
                + (try JSONEncoder().encode(record).count)*2
        }
        XCTAssertEqual(versions.count,17)
        XCTAssertLessThan(packed,bytes)
        XCTAssertTrue(try versions[7].read().hasSuffix("Revision 7\n"))
        print("Git history synthetic logical bytes: old=\(bytes), packed with metadata=\(packed)")
        }
    }
}
