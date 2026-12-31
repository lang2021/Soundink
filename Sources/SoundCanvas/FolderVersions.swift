import Foundation

/// Manual library checkpoints share Git objects, never automatic-history heads.
enum FolderVersions {
    struct Library: Codable, Equatable {
        var id = UUID().uuidString.lowercased()
        var path: String
        var enabled = false
        var initialized = false
    }
    private struct Registry: Codable { var schema = 1; var libraries: [Library] = [] }
    struct Note: Codable, Identifiable, Equatable {
        let id: String
        let path: String
        let origin: String
        let recording: Bool
        let moves: Int
        let checksum: String
    }
    struct Manifest: Codable { var schema = 1; let notes: [Note]; var changedCount = 0 }
    struct Capture { let library: Library; let notes: [Note]; let texts: [String: String] }
    struct Change: Identifiable, Equatable {
        let note: Note
        let kind: String
        let before: String
        let after: String
        var id: String { note.id }
    }
    struct Commit: Identifiable, Equatable {
        let id: String
        let date: Date
        let message: String
        let count: Int
    }
    struct Status { let library: Library; let changes: [Change]; let commits: [Commit] }
    struct Restore {
        let library: Library
        let note: Note
        let text: String
        let source: URL
        let entry: Entry?
        let base: Entry.Revision?
        let expected: String?
        let suggestedPath: String
    }

    private static var registryURL: URL { GitHistory.root.appending(path: "libraries.json") }
    private static func registry() throws -> Registry {
        let file = registryURL
        guard file.standardizedFileURL.path == file.resolvingSymlinksInPath().path else { throw Failure("Invalid library version index") }
        let value = Entry.files.fileExists(atPath: file.path)
            ? try JSONDecoder().decode(Registry.self, from: Data(contentsOf: file)) : Registry()
        guard value.schema == 1, Set(value.libraries.map(\.id)).count == value.libraries.count,
              Set(value.libraries.map(\.path)).count == value.libraries.count,
              value.libraries.allSatisfy({ UUID(uuidString: $0.id) != nil && $0.path.hasPrefix("/") }) else {
            throw Failure("Unsupported library version index")
        }
        return value
    }
    private static func persist(_ value: Registry) throws {
        try JSONEncoder().encode(value).write(to: registryURL, options: .atomic)
    }
    static func canonical(_ url: URL) -> URL { url.standardizedFileURL.resolvingSymlinksInPath() }
    static func root(_ url: URL) throws -> URL { canonical(try NoteFolder.available(canonical(url))) }
    static func library(_ url: URL) throws -> Library {
        let folder = try root(url)
        return try GitHistory.locked { _ in
            try registry().libraries.first { $0.path == folder.path } ?? Library(path: folder.path)
        }
    }
    @discardableResult static func enable(_ value: Bool, in url: URL) throws -> Library {
        let folder = try root(url)
        return try GitHistory.locked { _ in
            var index = try registry()
            let i = index.libraries.firstIndex { $0.path == folder.path } ?? index.libraries.count
            if i == index.libraries.count { index.libraries.append(Library(path: folder.path)) }
            index.libraries[i].enabled = value
            try persist(index)
            return index.libraries[i]
        }
    }
    @discardableResult static func initialize(_ url: URL) throws -> Library {
        let folder = try root(url)
        return try GitHistory.locked { _ in
            var index = try registry()
            guard let i = index.libraries.firstIndex(where: { $0.path == folder.path }), index.libraries[i].enabled else {
                throw Failure("Enable local versions first")
            }
            let repo = try GitHistory.repository(index.libraries[i].id)
            if !Entry.files.fileExists(atPath: repo.path) { try GitHistory.git(repo, ["init", "--bare", "--quiet", "--template="]) }
            index.libraries[i].initialized = true
            try persist(index)
            return index.libraries[i]
        }
    }
    private static func ref(_ library: Library) -> String { "refs/heads/libraries/\(library.id)/manual" }
    private static func head(_ library: Library) throws -> String? {
        let repo = try GitHistory.repository(library.id)
        let data = try GitHistory.git(repo, ["for-each-ref", "--format=%(objectname)", ref(library)])
        let hash = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return hash.isEmpty ? nil : try validated(hash)
    }
    private static func validated(_ hash: String) throws -> String {
        guard hash.range(of: "^[0-9a-f]{40,64}$", options: .regularExpression) != nil else { throw Failure("Invalid library version") }
        return hash
    }
    private static func manifest(_ commit: String?, library: Library) throws -> Manifest {
        guard let commit else { return Manifest(notes: []) }
        let bytes = try GitHistory.git(GitHistory.repository(library.id), ["show", try validated(commit) + ":manifest.json"])
        let value = try JSONDecoder().decode(Manifest.self, from: bytes)
        guard value.schema == 1, Set(value.notes.map(\.id)).count == value.notes.count,
              value.notes.allSatisfy({ UUID(uuidString: $0.id) != nil && $0.origin.hasPrefix("/") && $0.moves >= 0 }) else {
            throw Failure("Unsupported library snapshot")
        }
        return value
    }
    private static func text(_ note: Note, commit: String, library: Library) throws -> String {
        let data = try GitHistory.git(GitHistory.repository(library.id), ["show", try validated(commit) + ":notes/" + note.id + ".md"])
        guard let value = String(data: data, encoding: .utf8), GitHistory.digest(data) == note.checksum else {
            throw Failure("Library snapshot verification failed")
        }
        return value
    }
    /// This scan is deliberately strict: an unreadable subtree is not a deletion.
    static func capture(_ url: URL, ignoring: [String]) throws -> Capture {
        let folder = try root(url), excluded = Set(ignoring)
        var entries: [Entry] = []
        func walk(_ directory: URL, prefix: String) throws {
            for candidate in try Entry.files.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .isPackageKey], options: .skipsHiddenFiles) {
                if Task.isCancelled { throw CancellationError() }
                let info = try candidate.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .isPackageKey])
                guard info.isSymbolicLink != true else { continue }
                let file = canonical(candidate)
                let relative = prefix + file.lastPathComponent
                if info.isDirectory == true {
                    guard !excluded.contains(file.lastPathComponent), info.isPackage != true else { continue }
                    if Entry.isRecordingFolder(file) {
                        let entry = try Entry(file, relativeID: relative)
                        guard entry.current != nil else { throw Failure("Finish transcription before committing this library") }
                        let audioLock = try entry.lock(recording: true)
                        defer { try? audioLock.close() }
                        entries.append(entry)
                    } else { try walk(file, prefix: relative + "/") }
                } else if info.isRegularFile == true, ["md", "markdown"].contains(file.pathExtension.lowercased()) {
                    entries.append(try Entry(markdown: file, relativeID: relative))
                }
            }
        }
        try walk(folder, prefix: "")
        var captured: [(Entry, String, URL)] = []
        for entry in entries {
            let lock = try entry.lock(); defer { try? lock.close() }
            let physical = try manuscriptFile(entry.current)
            let info = try physical.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            let current = canonical(physical)
            guard info.isRegularFile == true, info.isSymbolicLink != true,
                  current.pathComponents.starts(with: canonical(folder).pathComponents) else { throw Failure("Unsafe manuscript path") }
            captured.append((entry, try String(contentsOf: current, encoding: .utf8), current))
        }
        return try GitHistory.locked { catalog in
            guard let library = try registry().libraries.first(where: { $0.path == folder.path }), library.enabled, library.initialized else {
                throw Failure("Initialize local versions first")
            }
            let previousCount = catalog.records.count
            var notes: [Note] = [], texts: [String: String] = [:]
            for (entry, text, current) in captured {
                let i = try GitHistory.index(entry.original, catalog: &catalog), record = catalog.records[i]
                notes.append(Note(id: record.id, path: entry.id, origin: current.path, recording: entry.status != "markdown",
                                  moves: record.moves.count, checksum: GitHistory.digest(Data(text.utf8))))
                texts[record.id] = text
            }
            if catalog.records.count != previousCount { try GitHistory.persist(catalog) }
            return Capture(library: library, notes: notes.sorted { $0.path < $1.path }, texts: texts)
        }
    }
    private static func manuscriptFile(_ url: URL?) throws -> URL {
        guard let url else { throw Failure("Manuscript unavailable") }; return url
    }
    private static func changes(_ captured: Capture, previous: Manifest, commit: String?, details: Bool = true) throws -> [Change] {
        let old = Dictionary(uniqueKeysWithValues: previous.notes.map { ($0.id, $0) })
        let current = Dictionary(uniqueKeysWithValues: captured.notes.map { ($0.id, $0) })
        var result: [Change] = []
        for note in captured.notes {
            let before = old[note.id]
            guard before?.checksum != note.checksum || before?.path != note.path else { continue }
            let prior = try (details ? before : nil).flatMap { item in try commit.map { try text(item, commit: $0, library: captured.library) } } ?? ""
            result.append(Change(note: note, kind: before == nil ? "added" : "modified", before: prior, after: details ? (captured.texts[note.id] ?? "") : ""))
        }
        for note in previous.notes where current[note.id] == nil {
            result.append(Change(note: note, kind: "deleted", before: try (details ? commit : nil).map { try text(note, commit: $0, library: captured.library) } ?? "", after: ""))
        }
        return result.sorted { $0.note.path < $1.note.path }
    }
    static func status(_ url: URL, ignoring: [String], details: Bool = true, historyLimit: Int = 100) throws -> Status {
        let library = try library(url)
        guard library.enabled, library.initialized else { return Status(library: library, changes: [], commits: []) }
        let captured = try capture(url, ignoring: ignoring)
        return try GitHistory.locked { _ in
            let last = try head(captured.library)
            return Status(library: captured.library, changes: try changes(captured, previous: manifest(last, library: captured.library), commit: last, details: details),
                          commits: details ? try commits(captured.library, limit: historyLimit) : [])
        }
    }
    private static var historyCache: [String: (String, [Commit])] = [:]
    private static func commits(_ library: Library, limit: Int) throws -> [Commit] {
        guard let last = try head(library) else { return [] }
        let key = GitHistory.root.path + library.id + ":" + String(limit)
        if let cached = historyCache[key], cached.0 == last { return cached.1 }
        let data = try GitHistory.git(GitHistory.repository(library.id), ["log", "-\(max(1, limit))", "--format=%H%x00%ct%x00%s", last])
        let rows = try String(decoding: data, as: UTF8.self).split(separator: "\n").map { line -> (String, Date, String) in
            let fields = line.split(separator: "\0", omittingEmptySubsequences: false)
            guard fields.count == 3, let seconds = Double(fields[1]) else { throw Failure("Invalid commit metadata") }
            return (try validated(String(fields[0])), Date(timeIntervalSince1970: seconds), String(fields[2]))
        }
        let queries = rows.map { $0.0 + ":manifest.json" }.joined(separator: "\n") + "\n"
        let bytes = try GitHistory.git(GitHistory.repository(library.id), ["cat-file", "--batch"], input: Data(queries.utf8))
        var offset = 0
        let result: [Commit] = try rows.map { row in
            guard let end = bytes[offset...].firstIndex(of: 10),
                  let size = Int(String(decoding: bytes[offset..<end], as: UTF8.self).split(separator: " ").last ?? ""),
                  size >= 0, end + 1 + size < bytes.count else { throw Failure("Invalid commit manifest") }
            let value = try JSONDecoder().decode(Manifest.self, from: bytes[(end+1)..<(end+1+size)])
            guard value.schema == 1 else { throw Failure("Unsupported library snapshot") }
            offset = end + 2 + size
            return Commit(id: row.0, date: row.1, message: row.2, count: value.changedCount)
        }
        if historyCache.count > 8 { historyCache.removeAll() }
        historyCache[key] = (last, result)
        return result
    }
    @discardableResult static func commit(_ captured: Capture, message: String) throws -> String {
        try GitHistory.locked { _ in
            let library = captured.library
            guard let active = try registry().libraries.first(where: { $0.id == library.id }), active.enabled, active.initialized else {
                throw Failure("Local versions are disabled")
            }
            let previous = try head(library)
            let pending = try changes(captured, previous: manifest(previous, library: library), commit: previous)
            guard !pending.isEmpty else { throw Failure("No changes to commit") }
            let repo = try GitHistory.repository(library.id)
            var stream = Data(); func line(_ text: String) { stream.append(Data((text + "\n").utf8)) }
            func blob(_ mark: Int, _ data: Data) { line("blob"); line("mark :\(mark)"); line("data \(data.count)"); stream.append(data); line("") }
            for (i, note) in captured.notes.enumerated() { blob(i + 1, Data((captured.texts[note.id] ?? "").utf8)) }
            blob(captured.notes.count + 1, try JSONEncoder().encode(Manifest(notes: captured.notes, changedCount: pending.count)))
            let title = message.trimmingCharacters(in: .whitespacesAndNewlines)
            let summary = title.isEmpty ? "Notes · " + Date().formatted(.iso8601) : title
            guard summary.utf8.count <= 2000, !summary.contains("\0") else { throw Failure("Commit message too long") }
            line("commit refs/heads/libraries/\(library.id)/pending")
            line("mark :\(captured.notes.count + 2)")
            line("committer Soundink <history@local.invalid> \(Int(Date().timeIntervalSince1970)) +0000")
            let data = Data(summary.utf8); line("data \(data.count)"); stream.append(data); line("")
            if let previous { line("from \(previous)") }
            line("deleteall")
            for (i, note) in captured.notes.enumerated() { line("M 100644 :\(i + 1) notes/\(note.id).md") }
            line("M 100644 :\(captured.notes.count + 1) manifest.json"); line("")
            line("get-mark :\(captured.notes.count + 2)"); line("done")
            let hash = try validated(String(decoding: GitHistory.git(repo, ["fast-import", "--quiet", "--done", "--force"], input: stream), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
            // Verify every manuscript before publishing the visible manual head.
            for note in captured.notes { _ = try text(note, commit: hash, library: library) }
            let commands = "update \(ref(library)) \(hash) \(previous ?? String(repeating: "0", count: 40))\ndelete refs/heads/libraries/\(library.id)/pending\n"
            try GitHistory.git(repo, ["update-ref", "--stdin"], input: Data(commands.utf8))
            GitHistory.scheduleMaintenance(library.id)
            return hash
        }
    }
    static func notes(in commit: String, library: Library) throws -> [Note] {
        try GitHistory.locked { _ in try manifest(commit, library: library).notes }
    }
    static func prepareRestore(_ note: Note, commit: String, library: Library) throws -> Restore {
        let captured: (String, URL, String?) = try GitHistory.locked { catalog in
            guard try manifest(commit, library: library).notes.contains(note) else { throw Failure("Note is not in this version") }
            var value = try text(note, commit: commit, library: library), origin = URL(fileURLWithPath: note.origin)
            let record = catalog.records.first { $0.id == note.id }
            if let record {
                for move in record.moves.dropFirst(note.moves) {
                    let old = URL(fileURLWithPath: move.from), next = URL(fileURLWithPath: move.to)
                    guard origin.path == old.path || (move.folder && origin.pathComponents.starts(with: old.pathComponents)) else { continue }
                    let target = move.folder ? next.appending(path: origin.pathComponents.dropFirst(old.pathComponents.count).joined(separator: "/")) : next
                    value = AudioReference.relocated(value, from: origin, to: target, movingBundle: move.folder ? old : nil); origin = target
                }
            }
            return (value, origin, record?.detached == false ? record?.path : nil)
        }
        let folder = URL(fileURLWithPath: library.path)
        var entry: Entry?
        if let path = captured.2 {
            let file = URL(fileURLWithPath: path)
            if file.pathComponents.starts(with: folder.pathComponents), Entry.files.fileExists(atPath: file.path) {
                let relative = file.pathComponents.dropFirst(folder.pathComponents.count).joined(separator: "/")
                entry = note.recording ? try Entry(file.deletingLastPathComponent(), relativeID: (relative as NSString).deletingLastPathComponent) : try Entry(markdown: file, relativeID: relative)
            }
        }
        let versions = try entry?.revisions()
        return Restore(library: library, note: note, text: captured.0, source: captured.1, entry: entry, base: versions?.last,
                       expected: try entry?.read(), suggestedPath: note.path + (note.recording ? ".md" : ""))
    }
    @discardableResult static func restore(_ request: Restore, newPath: String? = nil) throws -> String {
        guard try library(URL(fileURLWithPath: request.library.path)).enabled else { throw Failure("Local versions are disabled") }
        if let entry = request.entry, let base = request.base {
            try entry.revise(request.text, basedOn: base, expected: request.expected, restoring: true, source: request.source)
            return entry.id
        }
        let relative = newPath ?? request.suggestedPath
        let parts = relative.components(separatedBy: "/")
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains(":") && !$0.contains(where: \.isNewline) }),
              ["md", "markdown"].contains((relative as NSString).pathExtension.lowercased()) else { throw Failure("Choose a valid Markdown filename") }
        let folder = try root(URL(fileURLWithPath: request.library.path)), target = folder.appending(path: relative)
        guard target.resolvingSymlinksInPath().path == target.standardizedFileURL.path else { throw Failure("Unsafe restore destination") }
        try Entry.files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let incoming = AudioReference.relocated(request.text, from: request.source, to: target)
        try Data(incoming.utf8).write(to: target, options: .withoutOverwriting)
        return relative
    }
}
