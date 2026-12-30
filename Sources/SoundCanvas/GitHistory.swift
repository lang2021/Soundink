import Foundation
import CryptoKit

/// Local-only history. Git objects own revision bytes; the catalog owns note identity
/// and presentation. Neither the user's repository nor their Git configuration is used.
enum GitHistory {
    struct Snapshot: Codable {
        var commit: String
        var blob: String
        var label: String
        var origin: String
        var moveCount: Int
        var role: String
        var legacy: String?
        var raw: String?
        var checksum: String = ""
        var rawChecksum: String? = nil
    }
    struct Move: Codable { let from: String; let to: String; let folder: Bool }
    struct Record: Codable {
        var id = UUID().uuidString.lowercased()
        var path: String
        var snapshots: [Snapshot] = []
        var moves: [Move] = []
        var detached = false
        var detachedIdentity: String? = nil
    }
    struct Catalog: Codable { var schema = 1; var records: [Record] = [] }
    @TaskLocal static var storageOverride: URL?
    static let mutex = NSRecursiveLock()
    private static let maintenanceQueue = DispatchQueue(label:"local.soundink.history-maintenance",qos:.utility)
    private static var maintenance: [String:DispatchWorkItem] = [:]
    static var root: URL {
        if let storageOverride { return storageOverride }
        if let path = ProcessInfo.processInfo.environment["SOUNDINK_HISTORY_DIR"] {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        if let path = NoteFolder.override {
            return URL(fileURLWithPath: path).appending(path: ".soundink-test-state/History")
        }
        return Entry.home.appending(path: "Library/Application Support/SoundCanvas/History")
    }
    static func path(_ file: URL) -> String { file.standardizedFileURL.path }
    static func repository(_ id: String) throws -> URL {
        guard UUID(uuidString: id) != nil else { throw Failure("Invalid history identity") }
        let repo = root.appending(path: "history.git")
        guard repo.resolvingSymlinksInPath().path == repo.standardizedFileURL.path else {
            throw Failure("History repository must not be a symbolic link")
        }
        return repo
    }
    static func locked<T>(_ body: (inout Catalog) throws -> T) throws -> T {
        mutex.lock(); defer { mutex.unlock() }
        try Entry.files.createDirectory(at: root, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
        guard root.resolvingSymlinksInPath().path == root.standardizedFileURL.path else {
            throw Failure("History storage must not be a symbolic link")
        }
        let fd = open(root.appending(path: "lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw Failure("Cannot lock history storage") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw Failure("Cannot lock history storage") }
        defer { flock(fd, LOCK_UN) }
        let file = root.appending(path: "catalog.json")
        guard file.resolvingSymlinksInPath().path == file.standardizedFileURL.path else { throw Failure("Invalid history catalog") }
        var catalog = Entry.files.fileExists(atPath: file.path)
            ? try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: file)) : Catalog()
        guard catalog.schema == 1 else { throw Failure("Unsupported history format") }
        guard Set(catalog.records.map(\.id)).count == catalog.records.count,
              catalog.records.allSatisfy({ record in
                  UUID(uuidString:record.id) != nil && record.path.hasPrefix("/") && record.snapshots.allSatisfy {
                      $0.moveCount >= 0 && $0.moveCount <= record.moves.count &&
                      $0.commit.range(of:"^[0-9a-f]{40,64}$",options:.regularExpression) != nil
                  }
              }) else { throw Failure("Invalid history catalog") }
        return try body(&catalog)
    }
    static func persist(_ catalog: Catalog) throws {
        let file=root.appending(path:"catalog.json")
        if Entry.files.fileExists(atPath:file.path) {
            try Data(contentsOf:file).write(to:root.appending(path:"catalog.previous.json"),options:.atomic)
        }
        try JSONEncoder().encode(catalog).write(to:file,options:.atomic)
    }
    @discardableResult static func git(_ repo: URL, _ args: [String], input: Data? = nil) throws -> Data {
        let task = Process()
        let io=root.appending(path:".io")
        guard io.resolvingSymlinksInPath().path==io.standardizedFileURL.path else { throw Failure("Invalid Git history IO directory") }
        let temporary=io.appending(path:UUID().uuidString)
        try Entry.files.createDirectory(at:temporary,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        defer {try? Entry.files.removeItem(at:temporary)}
        func handle(_ name:String,_ contents:Data) throws -> FileHandle {
            let file=temporary.appending(path:name)
            guard Entry.files.createFile(atPath:file.path,contents:contents,attributes:[.posixPermissions:0o600]) else { throw Failure("Cannot prepare local Git transaction") }
            return try FileHandle(forUpdating:file)
        }
        let incoming=try handle("input",input ?? Data()), output=try handle("output",Data()), error=try handle("error",Data())
        defer {try? incoming.close();try? output.close();try? error.close()}
        task.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        task.arguments = ["-c", "core.hooksPath=/dev/null", "--git-dir=" + repo.path] + args
        var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
        env.merge(["GIT_CONFIG_NOSYSTEM":"1", "GIT_CONFIG_GLOBAL":"/dev/null",
                   "GIT_CONFIG_SYSTEM":"/dev/null", "GIT_TERMINAL_PROMPT":"0",
                   "GIT_AUTHOR_NAME":"Soundink", "GIT_AUTHOR_EMAIL":"history@local.invalid",
                   "GIT_COMMITTER_NAME":"Soundink", "GIT_COMMITTER_EMAIL":"history@local.invalid"], uniquingKeysWith: { _, new in new })
        task.environment = env
        task.standardOutput = output; task.standardError = error; task.standardInput = incoming
        try task.run()
        task.waitUntilExit()
        try output.seek(toOffset:0);try error.seek(toOffset:0)
        let bytes = try output.readToEnd() ?? Data()
        let problem = try error.read(upToCount:1024) ?? Data()
        guard task.terminationStatus == 0 else {
            throw Failure("Local Git history: " + String(decoding: problem.prefix(1024), as: UTF8.self))
        }
        return bytes
    }
    private static func timeLabel() -> String {
        let formatter=DateFormatter();formatter.locale=Locale(identifier:"en_US_POSIX")
        formatter.dateFormat="yyyy-MM-dd HH:mm:ss"
        return formatter.string(from:Date())
    }
    static func digest(_ data:Data) -> String { SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined() }
    static func matches(_ text:String, snapshot:Snapshot, record:Record) throws -> Bool {
        if snapshot.moveCount == record.moves.count { return snapshot.checksum == digest(Data(text.utf8)) }
        return try stored(snapshot,in:record) == text
    }
    static func append(_ data: Data, label: String, role: String, to record: inout Record,
                       legacy: String? = nil, raw: Data? = nil, continuing: Bool = false, at date:Date = Date()) throws {
        let repo = try repository(record.id)
        if !Entry.files.fileExists(atPath: repo.path) {
            try git(repo, ["init", "--bare", "--quiet", "--template="])
        }
        let checksum = digest(data), rawChecksum = raw.map(digest)
        if let legacy, record.snapshots.contains(where: { $0.legacy == legacy && $0.rawChecksum == rawChecksum }) { return }
        if continuing, record.snapshots.last?.role == "working" { record.snapshots.removeLast() }
        var snapshot = Snapshot(commit: "", blob: "", label: label, origin: record.path,
                                moveCount: record.moves.count, role: role, legacy: legacy, raw: nil,
                                checksum: checksum, rawChecksum: rawChecksum)
        var stream = Data()
        func line(_ value:String) { stream.append(Data((value+"\n").utf8)) }
        func blob(_ mark:Int,_ value:Data) {
            line("blob");line("mark :\(mark)");line("data \(value.count)")
            stream.append(value);line("")
        }
        blob(1,data)
        blob(2,try JSONEncoder().encode(snapshot))
        if let raw { blob(3,raw) }
        line("commit refs/heads/\(record.id)/pending");line("mark :4")
        line("committer Soundink <history@local.invalid> \(Int(date.timeIntervalSince1970)) +0000")
        let message=Data(label.utf8);line("data \(message.count)");stream.append(message);line("")
        if let parent=record.snapshots.last?.commit { line("from \(parent)") }
        line("deleteall");line("M 100644 :1 note.md");line("M 100644 :2 metadata.json")
        if raw != nil { line("M 100644 :3 legacy.md") }
        line("");line("get-mark :1");line("get-mark :4")
        if raw != nil { line("get-mark :3") }
        line("done")
        let ids=String(decoding:try git(repo,["fast-import","--quiet","--done"],input:stream),as:UTF8.self).split(whereSeparator:\.isNewline).map(String.init)
        guard ids.count == (raw == nil ? 2 : 3), ids.allSatisfy({$0.range(of:"^[0-9a-f]{40,64}$",options:.regularExpression) != nil}) else { throw Failure("Invalid Git history transaction") }
        snapshot.blob=ids[0];snapshot.commit=ids[1];snapshot.raw=raw == nil ? nil : ids[2]

        record.snapshots.append(snapshot)
    }
    static func finish(_ record: Record, catalog: Catalog) throws {
        let file=root.appending(path:"catalog.json")
        let previous: String?
        if Entry.files.fileExists(atPath:file.path) {
            previous=try JSONDecoder().decode(Catalog.self,from:Data(contentsOf:file)).records.first {$0.id==record.id}?.snapshots.last?.commit
        } else { previous=nil }
        if let head=record.snapshots.last?.commit {
            var refs=""
            if let previous { refs += "update refs/heads/\(record.id)/previous \(previous)\n" }
            refs += "update refs/heads/\(record.id)/history \(head)\ndelete refs/heads/\(record.id)/pending\n"
            try git(repository(record.id),["update-ref","--stdin"],input:Data(refs.utf8))
        }
        // Both the old catalog head and new snapshot remain reachable if this fails.
        try persist(catalog)
        scheduleMaintenance(record.id)
    }
    private static func scheduleMaintenance(_ id:String) {
        guard NoteFolder.override == nil else { return }
        maintenance["repository"]?.cancel()
        let location=root
        let work=DispatchWorkItem {
            guard location==root, Entry.files.fileExists(atPath:location.appending(path:"catalog.json").path),
                  let repo=try? repository(id) else { return }
            // Git's grace period retains recent unreachable autosave objects.
            _ = try? git(repo,["gc","--quiet","--prune=2.weeks.ago"])
        }
        maintenance["repository"]=work
        maintenanceQueue.asyncAfter(deadline:.now()+20,execute:work)
    }
    static func compact(in library:URL? = nil) throws {
        let repositories:[URL]=try locked { catalog in
            try catalog.records.filter { record in library.map { URL(fileURLWithPath:record.path).pathComponents.starts(with:$0.standardizedFileURL.pathComponents) } ?? true }
                .map { try repository($0.id) }
        }
        for repo in Set(repositories) { try git(repo,["gc","--quiet","--prune=2.weeks.ago"]) }
    }
    static func removing(_ file:URL, perform:(URL)throws->Void) throws {
        try locked { catalog in
            let before=catalog
            for i in catalog.records.indices {
                let note=URL(fileURLWithPath:catalog.records[i].path)
                if note.path==path(file) || note.pathComponents.starts(with:file.pathComponents) {
                    catalog.records[i].detached=true
                    catalog.records[i].detachedIdentity=fileIdentity(note)
                }
            }
            try persist(catalog)
            do { try perform(file) }
            catch { try persist(before); throw error }
        }
    }
    static func fileIdentity(_ note:URL) -> String? {
        guard let values=try? Entry.files.attributesOfItem(atPath:note.path),
              let device=values[.systemNumber],let inode=values[.systemFileNumber] else { return nil }
        return "\(device):\(inode)"
    }
    static func lookup(_ note:URL, catalog:inout Catalog) throws -> Int? {
        if let i=catalog.records.firstIndex(where:{!$0.detached && $0.path==path(note)}) { return i }
        if let identity=fileIdentity(note), let i=catalog.records.firstIndex(where:{$0.detached && $0.path==path(note) && $0.detachedIdentity==identity}) {
            catalog.records[i].detached=false;catalog.records[i].detachedIdentity=nil
            try persist(catalog)
            return i
        }
        return nil
    }
    static func index(_ note: URL, catalog: inout Catalog) throws -> Int {
        if let i=try lookup(note,catalog:&catalog) { return i }
        catalog.records.append(Record(path: path(note)))
        return catalog.records.count - 1
    }
    static func stored(_ snapshot: Snapshot, in record: Record) throws -> String {
        guard snapshot.commit.range(of: "^[0-9a-f]{40,64}$", options: .regularExpression) != nil else { throw Failure("Invalid history revision") }
        let repo = try repository(record.id)
        var text = String(decoding: try git(repo, ["show", snapshot.commit + ":note.md"]), as: UTF8.self)
        var origin = URL(fileURLWithPath: snapshot.origin)
        for move in record.moves.dropFirst(snapshot.moveCount) {
            let old = URL(fileURLWithPath: move.from), next = URL(fileURLWithPath: move.to)
            guard origin.path == old.path || (move.folder && origin.pathComponents.starts(with: old.pathComponents)) else { continue }
            let target = move.folder ? next.appending(path: origin.pathComponents.dropFirst(old.pathComponents.count).joined(separator: "/")) : next
            text = AudioReference.relocated(text, from: origin, to: target, movingBundle: move.folder ? old : nil)
            origin = target
        }
        return text
    }
    static func revision(_ snapshot: Snapshot, record: Record) -> Entry.Revision {
        Entry.Revision(id: URL(string: "soundink-history://\(record.id)/\(snapshot.commit)")!, label: snapshot.label)
    }
    static func read(_ id: URL) throws -> String {
        try locked { catalog in
            guard let record = catalog.records.first(where: { $0.id == id.host }),
                  let snapshot = record.snapshots.first(where: { $0.commit == id.lastPathComponent }) else {
                throw Failure("History revision unavailable")
            }
            return try stored(snapshot, in: record)
        }
    }
    static func origin(_ id: URL) -> URL {
        guard id.scheme == "soundink-history", let file = try? locked({ catalog in
            catalog.records.first(where: { $0.id == id.host }).map { URL(fileURLWithPath: $0.path) }
        }) else { return id }
        return file
    }
    static func revisions(note:URL,current:URL,label:String) throws -> [Entry.Revision] {
        try locked { catalog in
            guard let i=try lookup(note,catalog:&catalog),let last=catalog.records[i].snapshots.last else { return [] }
            let record=catalog.records[i]
            let same=try matches(String(contentsOf:current,encoding:.utf8),snapshot:last,record:record)
            var snapshots=record.snapshots
            if same {snapshots.removeLast()}
            return snapshots.map {revision($0,record:record)} + [Entry.Revision(
                id:current,label:label == "编辑" ? last.label : label,token:revisionToken(record),
                archive:same ? revision(last,record:record).id : nil)]
        }
    }
    static func revisionToken(_ record:Record) -> String? { record.snapshots.last?.role == "seed" ? nil : record.snapshots.last?.commit }
    static func token(_ note: URL) throws -> String? {
        try locked { catalog in
            guard let i=try lookup(note,catalog:&catalog) else { return nil }
            return revisionToken(catalog.records[i])
        }
    }
    static func save(_ text: String, note: URL, current: URL, previous: String,
                     label: String, continuing: Bool, seeds: [(URL, String)], base: Entry.Revision, expected: String) throws {
        try locked { catalog in
            let i = try index(note, catalog: &catalog)
            var record = catalog.records[i]
            guard revisionToken(record) == base.token,
                  try String(contentsOf:base.id,encoding:.utf8) == expected else { throw Failure("The note changed before history commit; draft retained") }
            guard current.resolvingSymlinksInPath().path == current.standardizedFileURL.path else { throw Failure("Invalid current note path") }
            if record.snapshots.isEmpty {
                for (file, title) in seeds {
                    let value = try String(contentsOf: file, encoding: .utf8)
                    try append(Data(AudioReference.relocated(value, from: file, to: note).utf8), label: title, role: "seed", to: &record)
                }
                if seeds.isEmpty { try append(Data(previous.utf8), label: "编辑前  " + timeLabel(), role: "seed", to: &record) }
                // Publish a reachable baseline before replacing the first working file.
                catalog.records[i]=record
                try finish(record,catalog:catalog)
            } else if let last = record.snapshots.last, try !matches(previous,snapshot:last,record:record) {
                try append(Data(previous.utf8), label: "外部修改  " + timeLabel(), role: "seed", to: &record)
            }
            try append(Data(text.utf8), label: label + "  " + timeLabel(), role: "working", to: &record, continuing: continuing)
            let existed = Entry.files.fileExists(atPath: current.path)
            let before = existed ? try Data(contentsOf: current) : nil
            do {
                try Data(text.utf8).write(to: current, options: .atomic)
                catalog.records[i] = record
                try finish(record, catalog: catalog)
            } catch {
                if let before { try before.write(to: current, options: .atomic) }
                else if Entry.files.fileExists(atPath: current.path) { try Entry.files.removeItem(at: current) }
                throw error
            }
        }
    }
    static func migrate(note: URL, legacy: URL, recording: Bool) throws {
        let info:URLResourceValues
        do { info=try legacy.resourceValues(forKeys:[.isDirectoryKey]) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile { return }
        guard legacy.resolvingSymlinksInPath().path == legacy.standardizedFileURL.path,
              info.isDirectory == true else {
            throw Failure("Legacy history directory unavailable")
        }
        let old = try Entry.files.contentsOfDirectory(at: legacy, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            .filter { $0.pathExtension == "md" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !old.isEmpty else { return }
        try locked { catalog in
            let i = try index(note, catalog: &catalog)
            var record = catalog.records[i]
            let current = recording ? note.deletingLastPathComponent().appending(path: "current.md") : note
            if recording && record.snapshots.isEmpty && Entry.files.fileExists(atPath:current.path) {
                guard let last=old.last,
                      try Data(contentsOf:current) == Data(AudioReference.relocated(String(contentsOf:last,encoding:.utf8),from:last,to:current).utf8) else {
                    throw Failure("A different current.md already exists; old history retained")
                }
            }
            if recording && record.snapshots.isEmpty {
                for (file, label) in [(note,"原稿"), (note.deletingLastPathComponent().appending(path:"corrected.md"),"AI 校对稿")] where Entry.files.fileExists(atPath:file.path) {
                    try append(Data(contentsOf: file), label: label, role:"seed", to:&record)
                }
            }
            var checked: [(URL, Data, String)] = []
            for file in old {
                let info = try file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.contentModificationDateKey])
                guard info.isRegularFile == true, info.isSymbolicLink != true else { throw Failure("Unsafe legacy history file") }
                let data = try Data(contentsOf:file)
                guard let text = String(data:data,encoding:.utf8) else { throw Failure("History is not UTF-8; original retained") }
                let normalized = AudioReference.relocated(text, from:file, to:note)
                let stem=file.deletingPathExtension().lastPathComponent, parts=stem.components(separatedBy:"_")
                let label=recording && parts.count==4 ? parts[3]+"  "+parts[1]+" "+parts[2].replacingOccurrences(of:"-",with:":") : stem
                try append(Data(normalized.utf8), label:label, role:"legacy", to:&record, legacy:path(file), raw:data, at:info.contentModificationDate ?? Date())
                let raw = try verifyLegacyBlob(record, legacy:path(file), data:data)
                guard try git(repository(record.id),["cat-file","blob",raw])==data else { throw Failure("History verification failed") }
                checked.append((file,data,raw))
                catalog.records[i]=record
                try finish(record,catalog:catalog)
            }
            if recording && !Entry.files.fileExists(atPath:current.path), let last = checked.last {
                let text = AudioReference.relocated(String(decoding:last.1,as:UTF8.self), from:last.0, to:current)
                try Data(text.utf8).write(to:current,options:.withoutOverwriting)
                let dates = try last.0.resourceValues(forKeys:[.contentModificationDateKey])
                if let date=dates.contentModificationDate { try Entry.files.setAttributes([.modificationDate:date],ofItemAtPath:current.path) }
            }
            if Entry.files.fileExists(atPath:current.path) {
                let text = try String(contentsOf:current,encoding:.utf8)
                let lastText = try record.snapshots.last.map { try stored($0,in:record) }
                if lastText != text || (!recording && record.snapshots.last?.role != "working") {
                    try append(Data(text.utf8),label:"当前笔记",role:"working",to:&record)
                }
            }
            catalog.records[i]=record
            try finish(record,catalog:catalog)
            // Verify exact original bytes from Git before retiring each legacy copy.
            for (file,data,raw) in checked {
                guard try git(repository(record.id),["cat-file","blob",raw]) == data,
                      try Data(contentsOf:file) == data else { throw Failure("History changed during migration; old copies retained") }
            }
            for (file,data,_) in checked {
                guard try Data(contentsOf:file)==data else { throw Failure("History changed during cleanup; remaining copies retained") }
                try Entry.files.removeItem(at:file)
            }
            if try Entry.files.contentsOfDirectory(atPath:legacy.path).isEmpty { try Entry.files.removeItem(at:legacy) }
            let parent=legacy.deletingLastPathComponent()
            if parent.lastPathComponent == ".soundcanvas-history", try Entry.files.contentsOfDirectory(atPath:parent.path).isEmpty { try Entry.files.removeItem(at:parent) }
        }
    }
    private static func verifyLegacyBlob(_ record:Record, legacy:String, data:Data) throws -> String {
        guard let raw=record.snapshots.last(where:{$0.legacy==legacy && $0.rawChecksum == digest(data)})?.raw else { throw Failure("History verification failed") }
        return raw
    }
    static func relocate(from:URL,to:URL,folder:Bool) throws {
        try locked { catalog in
            for i in catalog.records.indices where !catalog.records[i].detached {
                let note=URL(fileURLWithPath:catalog.records[i].path)
                guard note.path==path(from) || (folder && note.pathComponents.starts(with:from.pathComponents)) else { continue }
                let target=folder ? to.appending(path:note.pathComponents.dropFirst(from.pathComponents.count).joined(separator:"/")) : to
                guard !catalog.records.contains(where:{!$0.detached && $0.path==path(target) && $0.id != catalog.records[i].id}) else { throw Failure("History already exists at destination") }
                catalog.records[i].moves.append(Move(from:path(from),to:path(to),folder:folder))
                catalog.records[i].path=path(target)
            }
            try persist(catalog)
        }
    }
    /// Explicit bulk migration also finds orphaned snapshots and attached takes,
    /// which the visible-note scanner intentionally omits.
    static func migrateLibrary(_ library: URL) throws -> Int {
        let library = try NoteFolder.available(library)
        var count = 0
        func walk(_ folder: URL) throws {
            for item in try Entry.files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey,.isSymbolicLinkKey,.isPackageKey]) {
                let info = try item.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey,.isPackageKey])
                guard info.isDirectory == true, info.isSymbolicLink != true, info.isPackage != true,
                      ![".git",".soundink-test-state"].contains(item.lastPathComponent),
                      !NoteFolder.defaultIgnored.contains(item.lastPathComponent) else { continue }
                if item.lastPathComponent == ".soundcanvas-history" {
                    for legacy in try Entry.files.contentsOfDirectory(at:item,includingPropertiesForKeys:nil) {
                        let info=try legacy.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
                        guard info.isSymbolicLink != true else { throw Failure("Unsafe legacy history directory") }
                        guard info.isDirectory == true else { continue }
                        try migrate(note:folder.appending(path:legacy.lastPathComponent),legacy:legacy,recording:false)
                        count += 1
                    }
                } else {
                    if Entry.isRecordingFolder(item) {
                        let history=item.appending(path:"history")
                        if Entry.files.fileExists(atPath:history.path) {
                            try migrate(note:item.appending(path:"original.md"),legacy:history,recording:true)
                            count += 1
                        }
                    }
                    try walk(item)
                }
            }
        }
        try walk(library)
        if NoteFolder.override == nil {
            let recent=NoteFolder.defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("recent:") }
                .values.compactMap { $0 as? [String] }.flatMap { $0 }
            for path in Set(recent) where path.hasPrefix("/") {
                let file=URL(fileURLWithPath:path).standardizedFileURL
                guard ["md","markdown"].contains(file.pathExtension.lowercased()),
                      !file.pathComponents.starts(with:library.pathComponents) else { continue }
                let legacy=file.deletingLastPathComponent().appending(path:".soundcanvas-history").appending(path:file.lastPathComponent)
                let existed=Entry.files.fileExists(atPath:legacy.path)
                try migrate(note:file,legacy:legacy,recording:false)
                if existed {count += 1}
            }
        }
        return count
    }
}
