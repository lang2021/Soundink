import SwiftUI
import UniformTypeIdentifiers

enum DiaryAction: Equatable {
    case shortcuts, newNote, newFolder, newRecording, recent, reload, format(MarkdownAction), zoom(Int)
    case library, find, replace, plain, export, list, settings, save, source, focus, palette, printNote, html
}

extension Recorder {
    /// The New Note command stays independent of the recording session.
    func newNote() -> String? {
        guard canBrowse, prompt == nil, removal == nil, saveEdits() else { return nil }
        do {
            let id = try JournalOutput.createNote(beside: selected, directory: library.creationDirectory)
            if !library.browsing { library.directory = nil }
            library.close()
            checkForUpdates()
            library.reveal(id)
            select(id)
            guard selected?.id == id, editor.document?.id == id else {
                throw Failure(InterfaceLanguage.current("笔记已创建，但无法打开。", "The new note could not be opened."))
            }
            editor.edit()
            return id
        } catch {
            message = error.localizedDescription
            return nil
        }
    }
}

struct LibraryItem: Identifiable {
    let id: String
    let depth: Int
    var entry: Entry?
    var expanded: Bool?
}

enum NoteSort: String, Encodable {
    case modified, created, filename
}

enum NoteDirection: String, Encodable {
    case ascending, descending
}

@MainActor
final class LibrarySearch: ObservableObject {
    @Published var showing = false
    @Published var query = ""
    @Published var hits = Set<String>()
    var headlineHits = Set<String>()
    @Published var searching = false
    @Published var focus = 0
    @Published var listFocus = 0
    @Published private(set) var pinned: Set<String>
    private let defaults: UserDefaults
    @Published var recentOnly = false
    @Published var folders: [String] = []
    @Published var noteSort: NoteSort {
        didSet { defaults.set(noteSort.rawValue, forKey: "noteSort") }
    }
    @Published var noteDirection: NoteDirection {
        didSet { defaults.set(noteDirection.rawValue, forKey: "noteDirection") }
    }
    @Published var foldersEnabled: Bool {
        didSet {
            defaults.set(foldersEnabled, forKey: "foldersEnabled")
            if !foldersEnabled { directory = nil }
        }
    }
    @Published private(set) var collapsed: Set<String>
    private var collapsedKey: String { "collapsed:" + folder }
    // An explicitly chosen folder takes precedence over the selected note for creation.
    @Published var directory: String?
    var browsing: Bool { foldersEnabled && !recentOnly && query.isEmpty }
    var creationDirectory: String? { browsing ? directory : nil }

    func browse(_ path: String) {
        guard foldersEnabled else { return }
        close()
        recentOnly = false
        directory = path
        if !path.isEmpty, !folders.contains(path) { folders.append(path) }
        expand(path)
    }

    func toggleFolder(_ path: String) {
        guard browsing else { return }
        if collapsed.remove(path) != nil {
            directory = path
        } else {
            collapsed.insert(path)
            directory = (path as NSString).deletingLastPathComponent
        }
        defaults.set(Array(collapsed), forKey: collapsedKey)
    }

    func reveal(_ id: String) {
        guard foldersEnabled, !id.hasPrefix("/") else { return }
        expand((id as NSString).deletingLastPathComponent)
    }

    private func expand(_ folder: String) {
        var path = folder
        var updated = collapsed
        while !path.isEmpty {
            updated.remove(path)
            path = (path as NSString).deletingLastPathComponent
        }
        if updated != collapsed {
            collapsed = updated
            defaults.set(Array(updated), forKey: collapsedKey)
        }
    }

    func renamed(_ old: String, to new: String) {
        guard old != new else { return }
        func updated(_ path: String) -> String {
            guard path == old || path.hasPrefix(old + "/") else { return path }
            return new + path.dropFirst(old.count)
        }
        pinned = Set(pinned.map(updated))
        collapsed = Set(collapsed.map(updated))
        recentIDs = recentIDs.filter { $0 != new && !$0.hasPrefix(new + "/") }.map(updated)
        hits = Set(hits.map(updated))
        directory = directory.map(updated)
        defaults.set(Array(pinned), forKey: key)
        defaults.set(Array(collapsed), forKey: collapsedKey)
        defaults.set(recentIDs, forKey: recentKey)
    }

    func moved(_ old: String, to id: String) {
        if pinned.remove(old) != nil {
            pinned.insert(id)
            defaults.set(Array(pinned), forKey: key)
        }
        recentIDs = recentIDs.filter { $0 != id }.map { $0 == old ? id : $0 }
        defaults.set(recentIDs, forKey: recentKey)
        if hits.remove(old) != nil { hits.insert(id) }
        directory = (id as NSString).deletingLastPathComponent
        reveal(id)
    }

    @Published private(set) var recentIDs: [String]
    private var folder: String
    private var key: String { "pinned:" + folder }
    private var recentKey: String { "recent:" + folder }

    func useFolder(_ url: URL) {
        close()
        recentOnly = false
        directory = nil
        folder = url.standardizedFileURL.path
        folders = []
        collapsed = Set(defaults.stringArray(forKey: collapsedKey) ?? [])
        pinned = Set(defaults.stringArray(forKey: key) ?? [])
        recentIDs = defaults.stringArray(forKey: recentKey) ?? []
    }

    func includingExternalNotes(_ entries: [Entry]) -> [Entry] {
        let outside = recentIDs.compactMap { path -> Entry? in
            guard path.hasPrefix("/"), let entry = try? Entry.openedMarkdown(URL(fileURLWithPath: path)),
                  entry.id == path else { return nil }
            return entry
        }
        return entries + outside
    }

    func opened(_ id: String) {
        directory = nil
        guard recentIDs.first != id else { return }
        recentIDs = [id] + recentIDs.filter { $0 != id }
        defaults.set(recentIDs, forKey: recentKey)
    }

    init(defaults: UserDefaults = .standard, root: URL = Entry.root) {
        self.defaults = defaults
        noteSort = NoteSort(rawValue: defaults.string(forKey: "noteSort") ?? "") ?? .modified
        noteDirection = NoteDirection(rawValue: defaults.string(forKey: "noteDirection") ?? "") ?? .descending
        foldersEnabled = defaults.object(forKey: "foldersEnabled") as? Bool ?? true
        collapsed = Set(defaults.stringArray(forKey: "collapsed:" + root.standardizedFileURL.path) ?? [])
        recentIDs = defaults.stringArray(forKey: "recent:" + root.standardizedFileURL.path) ?? []
        folder = root.standardizedFileURL.path
        pinned = Set(defaults.stringArray(forKey: "pinned:" + root.standardizedFileURL.path) ?? [])
    }

    func forget(_ id: String) {
        if pinned.remove(id) != nil { defaults.set(Array(pinned), forKey: key) }
        recentIDs.removeAll { $0 == id }
        defaults.set(recentIDs, forKey: recentKey)
        hits.remove(id)
    }

    func forgetFolder(_ path: String) {
        func inside(_ id: String) -> Bool { id == path || id.hasPrefix(path + "/") }
        if let directory, inside(directory) { self.directory = nil }
        folders.removeAll(where: inside)
        collapsed = collapsed.filter { !inside($0) }
        pinned = pinned.filter { !inside($0) }
        recentIDs.removeAll(where: inside)
        hits = hits.filter { !inside($0) }
        defaults.set(Array(pinned), forKey: key)
        defaults.set(Array(collapsed), forKey: collapsedKey)
        defaults.set(recentIDs, forKey: recentKey)
    }

    func toggle(_ id: String) {
        if !pinned.insert(id).inserted { pinned.remove(id) }
        defaults.set(Array(pinned), forKey: key)
    }

    func open() {
        showing = true
        focus += 1
    }

    func close() {
        query = ""
        showing = false
    }

    func visible(_ entries: [Entry]) -> [Entry] {
        outline(entries).compactMap(\.entry)
    }

    private func precedes(_ lhs: Entry, _ rhs: Entry) -> Bool {
        if pinned.contains(lhs.id) != pinned.contains(rhs.id) { return pinned.contains(lhs.id) }
        let order: ComparisonResult
        switch noteSort {
        case .created: order = lhs.createdAt.compare(rhs.createdAt)
        case .modified: order = lhs.modifiedAt.compare(rhs.modifiedAt)
        case .filename:
            order = (lhs.id as NSString).lastPathComponent.localizedStandardCompare(
                (rhs.id as NSString).lastPathComponent)
        }
        if order == .orderedSame { return lhs.id < rhs.id }
        return order == (noteDirection == .ascending ? .orderedAscending : .orderedDescending)
    }

    func outline(_ entries: [Entry]) -> [LibraryItem] {
        var notes = entries.filter { (recentOnly || !$0.isExternal) && (query.isEmpty || hits.contains($0.id)) }
        if recentOnly {
            let lookup = Dictionary(notes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            notes = recentIDs.compactMap { lookup[$0] }
        } else {
            notes.sort(by: precedes)
        }
        if !query.isEmpty {
            notes = notes.filter { headlineHits.contains($0.id) } + notes.filter { !headlineHits.contains($0.id) }
        }
        guard browsing else { return notes.map { LibraryItem(id: $0.id, depth: 0, entry: $0) } }

        let grouped = Dictionary(grouping: notes) { NoteDirectory.parent(of: $0) }
        var paths = Set(folders)
        for id in grouped.keys {
            var path = id
            while !path.isEmpty {
                paths.insert(path)
                path = (path as NSString).deletingLastPathComponent
            }
        }
        let children = Dictionary(grouping: paths) { ($0 as NSString).deletingLastPathComponent }
        var result = [LibraryItem]()
        func append(_ parent: String, depth: Int) {
            let siblings = (children[parent] ?? []).sorted { lhs, rhs in
                if pinned.contains(lhs) != pinned.contains(rhs) { return pinned.contains(lhs) }
                return lhs.localizedStandardCompare(rhs) == .orderedAscending
            }
            for path in siblings {
                let expanded = !collapsed.contains(path)
                result.append(LibraryItem(id: path, depth: depth, expanded: expanded))
                if expanded { append(path, depth: depth + 1) }
            }
            for note in grouped[parent] ?? [] {
                result.append(LibraryItem(id: note.id, depth: depth, entry: note))
            }
        }
        append("", depth: 0)
        return result
    }

    nonisolated static func headlines(_ query: String, in entries: [Entry], previews: [String: JournalPreview]) -> Set<String> {
        Set(entries.compactMap { entry -> String? in
            let preview = previews[entry.id]
            let fields = [entry.id, entry.started, preview?.title ?? "", preview?.detail ?? ""]
            return fields.contains { $0.localizedCaseInsensitiveContains(query) } ? entry.id : nil
        })
    }

    nonisolated static func matches(_ query: String, in entries: [Entry]) async -> Set<String> {
        var results = Set<String>()
        for entry in entries {
            if Task.isCancelled { break }
            if entry.started.localizedCaseInsensitiveContains(query) || entry.id.localizedCaseInsensitiveContains(query)
                || entry.recordingTitle?.localizedCaseInsensitiveContains(query) == true
                || (try? entry.read().localizedCaseInsensitiveContains(query)) == true {
                results.insert(entry.id)
            }
        }
        return results
    }
}

extension JournalEditor {
    var snapshot: String? {
        guard let page else { return nil }
        guard editing else { return page.original }
        return sourceMode ? draft : page.markdown(for: draft)
    }

    var visibleFile: URL? {
        guard !dirty, let document else { return nil }
        return raw ? document.entry.original : document.base.id
    }

    func changedOnDisk(_ fresh: Entry?) -> Bool {
        guard let fresh else { return true }
        guard let document else { return fresh.current != nil }
        if fresh.current != document.base.id || (try? fresh.read()) != document.text { return true }
        return raw && (try? fresh.read(raw: true)) != page?.original
    }
}

enum NoteDirectory {
    static func parent(of entry: Entry?) -> String {
        guard let entry, !entry.isExternal else { return "" }
        return (entry.id as NSString).deletingLastPathComponent
    }

    static func allowed(_ name: String, ignoring ignored: Set<String> = Set(NoteFolder.ignored)) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && name.utf8.count <= 255 &&
        name.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\:").union(.controlCharacters)) == nil &&
        !ignored.contains(name)
    }

    private static func visible(_ url: URL) -> Bool {
        guard let info = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .isHiddenKey])
        else { return false }
        return info.isDirectory == true && info.isSymbolicLink != true && info.isPackage != true &&
            info.isHidden != true && !Entry.isRecordingFolder(url)
    }

    static func resolve(_ path: String, in root: URL) throws -> URL {
        var current = try NoteFolder.available(root)
        guard !Entry.isRecordingFolder(current) else {
            throw Failure(InterfaceLanguage.current("请选择有效的笔记文件夹。", "Select a valid notes folder."))
        }
        if !path.isEmpty {
            for name in path.components(separatedBy: "/") {
                guard allowed(name), visible(current.appending(path: name)) else {
                    throw Failure(InterfaceLanguage.current("笔记文件夹不可用。", "Notes folder unavailable."))
                }
                current = current.appending(path: name)
            }
        }
        return current
    }

    static func folderURL(_ path: String) throws -> URL {
        guard !path.isEmpty else {
            throw Failure(InterfaceLanguage.current("请选择子文件夹。", "Select a subfolder."))
        }
        return try resolve(path, in: Entry.root)
    }

    static func create(_ value: String, under path: String, in root: URL = Entry.root) throws -> String {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard allowed(name) else {
            throw Failure(InterfaceLanguage.current("请输入有效的文件夹名称，避开隐藏或忽略的目录。",
                                                    "Choose a valid name outside hidden or ignored folders."))
        }
        let parent = try resolve(path, in: root)
        do {
            try Entry.files.createDirectory(at: parent.appending(path: name), withIntermediateDirectories: false)
        } catch CocoaError.fileWriteFileExists {
            throw Failure(InterfaceLanguage.current("已存在同名项目，请换个名称。", "That name is taken. Choose another name."))
        }
        return path.isEmpty ? name : path + "/" + name
    }
}

enum JournalOutput {
    /// Scratch creates a titled Markdown file in the selected note's parent.
    /// A recording's private directory must never become that parent.
    static func createNote(beside entry: Entry?, directory path: String? = nil, in root: URL = Entry.root,
                           template: String = NoteFolder.template, at date: Date = Date()) throws -> String {
        let library = try NoteFolder.available(root)
        let parent = path ?? NoteDirectory.parent(of: entry)
        let directory = try NoteDirectory.resolve(parent, in: library)
        let fallback = InterfaceLanguage.current("未命名", "Untitled")
        let pattern = template.trimmingCharacters(in: .whitespacesAndNewlines)
        let counter = NoteFolder.nextCounter(in: library)
        var suffix = 0
        var previous: String?
        while true {
            let expanded = NoteFolder.name(pattern, at: date, counter: counter + suffix)
            let sanitized = expanded.components(separatedBy: CharacterSet.controlCharacters.union(
                CharacterSet(charactersIn: "/\\:"))).joined(separator: "-")
                .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
            var stem = ""
            for character in sanitized {
                guard stem.utf8.count + character.utf8.count <= 180 else { break }
                stem.append(character)
            }
            if stem.isEmpty { stem = fallback }
            // A long title may have truncated the counter, so always make progress.
            let heading = stem
            if previous == heading { stem += "-\(suffix)" }
            previous = heading
            let filename = stem + ".md"
            let file = directory.appending(path: filename)
            do {
                try Data("# \(heading)\n\n".utf8).write(to: file, options: .withoutOverwriting)
                if !pattern.isEmpty { NoteFolder.incrementCounter(in: library) }
                return parent.isEmpty ? filename : parent + "/" + filename
            } catch CocoaError.fileWriteFileExists {
                suffix += 1
            }
        }
    }

    // Preserve literal examples in inline code. Strip only the fixed palette
    // written by the editor and paired highlights from reader-facing text.
    static func unmarked(_ line: String) -> String {
        guard line.contains("==") || line.contains("<span") else { return line }
        return line.split(separator: "\u{60}", omittingEmptySubsequences: false).enumerated().map { i, fragment in
            if !i.isMultiple(of: 2) { return String(fragment) }
            return String(fragment)
                .replacingOccurrences(of: ##"<span style="color:#(?:B42318|175CD3|087443)">(.+?)</span>"##,
                                      with: "$1", options: .regularExpression)
                .replacingOccurrences(of: #"(?<![=\\])==([^=\n]+?)==(?!=)"#, with: "$1", options: .regularExpression)
        }.joined(separator: "\u{60}")
    }

    static func plain(_ markdown: String) -> String {
        let marker = try! NSRegularExpression(pattern: #"^\s*(?:>\s*)*(?:#{1,6}\s+|[-*+]\s+|\d+[.)]\s+)?"#)
        var fenced = false
        let text = AudioReference.stripped(markdown)
        return text.components(separatedBy: "\n").compactMap { line -> String? in
            if line.hasPrefix("```") { fenced.toggle(); return nil }
            if fenced { return line }
            let body = marker.stringByReplacingMatches(in: line, range: NSRange(line.startIndex..., in: line),
                                                       withTemplate: "")
            guard let formatted = try? AttributedString(markdown: unmarked(body), options: .init(
                interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return body }
            return String(formatted.characters)
        }.joined(separator: "\n")
    }

    @MainActor
    static func copy(_ text: String, to clipboard: NSPasteboard = .general) -> Bool {
        clipboard.clearContents()
        return clipboard.setString(text, forType: .string)
    }

    static func filename(_ markdown: String, started: String) -> String {
        let heading = JournalPage(markdown: markdown, started: started).title
        let name = heading.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        var stem = ""
        for c in (name.isEmpty ? started : name) {
            guard stem.utf8.count + c.utf8.count <= 180 else { break }
            stem.append("/:".contains(c) ? "-" : c)
        }
        return (stem.isEmpty ? "语音日记" : stem) + ".md"
    }

    static func write(_ markdown: String, to file: URL, root: URL = Entry.root) throws {
        let folder = root.resolvingSymlinksInPath().standardizedFileURL.path.lowercased()
        let path = file.resolvingSymlinksInPath().standardizedFileURL.path.lowercased()
        guard !path.hasPrefix(folder + "/"), path != folder else {
            throw Failure("请选择日记库以外的位置，以免覆盖原稿或历史。")
        }
        try Data(markdown.utf8).write(to: file, options: .atomic)
    }

    static func duplicate(_ entry: Entry, in root: URL = Entry.root) throws -> String {
        guard let source = entry.current else { throw Failure("没有可复制的正文") }
        let directory = entry.isExternal ? try NoteFolder.available(root) : source.deletingLastPathComponent()
        let folder = entry.isExternal ? "" : NoteDirectory.parent(of: entry)
        let parent = entry.status == "markdown" ? directory : try NoteDirectory.resolve(folder, in: root)
        let stem = entry.status == "markdown" ? entry.original.deletingPathExtension().lastPathComponent : JournalPreview(entry).title
        let name = stem.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let original = try entry.read()
        let assets = parent.appending(path: "assets-" + UUID().uuidString)
        do {
            let text = try AudioReference.copyPictures(original, from: source, to: assets)
            for n in 1...1000 {
                let suffix = n == 1 ? "" : "-\(n)"
                let filename = String(name.prefix(60)) + (entry.isExternal ? "" : " 副本") + suffix + ".md"
                let file = parent.appending(path: filename)
                guard !Entry.files.fileExists(atPath: parent.appending(path: ".soundcanvas-history/" + filename).path) else { continue }
                let copy = AudioReference.relocated(text, from: source, to: file, includePictures: false)
                do {
                    try Data(copy.utf8).write(to: file, options: .withoutOverwriting)
                    return folder.isEmpty ? filename : folder + "/" + filename
                } catch CocoaError.fileWriteFileExists { continue }
            }
            throw Failure("无法分配副本名称")
        } catch {
            try? Entry.files.removeItem(at: assets)
            throw error
        }
    }

    static func writeExport(_ markdown: String, from source: URL, to file: URL) throws {
        let assets = file.deletingLastPathComponent().appending(path: "assets-" + UUID().uuidString)
        do {
            let text = try AudioReference.copyPictures(markdown, from: source, to: assets)
            try write(AudioReference.relocated(text, from: source, to: file, includePictures: false), to: file)
        } catch {
            try? Entry.files.removeItem(at: assets)
            throw error
        }
    }

    @MainActor
    static func export(_ markdown: String, from source: URL, started: String, window: NSWindow, error: @escaping (String) -> Void) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = filename(markdown, started: started)
        panel.prompt = "导出"
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            do { try writeExport(markdown, from: source, to: url) }
            catch let failure { error(failure.localizedDescription) }
        }
    }
}

enum LibraryTarget {
    case note(NoteTarget)
    case folder(FolderTarget)

    var id: String {
        switch self {
        case .note(let note): note.entry.id
        case .folder(let folder): folder.id
        }
    }

    var title: String {
        switch self {
        case .note(let note): note.title
        case .folder(let folder): folder.url.lastPathComponent
        }
    }

    var isFolder: Bool {
        if case .folder = self { return true }
        return false
    }

    func rename(_ value: String) throws -> String {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw Failure(InterfaceLanguage.current("请输入有效名称。", "Enter a valid name."))
        }
        if name == title { return id }
        let parent = (id as NSString).deletingLastPathComponent
        switch self {
        case .folder(let folder):
            guard NoteDirectory.allowed(name) else {
                throw Failure(InterfaceLanguage.current("请输入有效的文件夹名称，避开隐藏或忽略的目录。",
                                                        "Choose a valid name outside hidden or ignored folders."))
            }
            let renamed = parent.isEmpty ? name : parent + "/" + name
            try folder.perform { url in
                let destination = url.deletingLastPathComponent().appending(path: name)
                try renameExclusive(url, destination)
                do { _ = try NoteDirectory.folderURL(renamed) }
                catch {
                    try renameExclusive(destination, url)
                    throw error
                }
            }
            return renamed
        case .note(let note):
            if note.bundle {
                try note.setRecordingTitle(name)
                return id
            }
            let stem = name.lowercased().hasSuffix(".md") ? String(name.dropLast(3)) : name
            return try note.move(to: parent, filename: stem + "." + note.target.pathExtension)
        }
    }

    func contains(_ entry: Entry) -> Bool {
        switch self {
        case .note(let note): entry.id == note.entry.id
        case .folder(let folder): entry.id.hasPrefix(folder.id + "/")
        }
    }
}

struct FolderTarget {
    let id: String
    let url: URL
    private let identity: NSObject

    init(_ path: String) throws {
        id = path
        url = try NoteDirectory.folderURL(path)
        guard let identity = try url.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier as? NSObject else {
            throw Failure(InterfaceLanguage.current("无法确认文件夹位置。", "Could not verify the folder."))
        }
        self.identity = identity
    }

    func relocate(to destination: URL) throws {
        var changes = [(URL, Data, Data)]()
        for entry in try Entry.list(in: url, ignoring: []) where entry.status != "audio" {
            for version in try entry.revisions() {
                let source = version.id
                let relative = source.pathComponents.dropFirst(url.pathComponents.count).joined(separator: "/")
                let next = destination.appending(path: relative)
                let content = try version.read()
                let relocated = AudioReference.relocated(content, from: source, to: next, movingBundle: url)
                if content != relocated { changes.append((next, Data(content.utf8), Data(relocated.utf8))) }
            }
        }
        try renameExclusive(url, destination)
        var count = 0
        do {
            for (file, before, after) in changes {
                guard try Data(contentsOf: file) == before else { throw Failure("文件已变更") }
                try after.write(to: file, options: .atomic)
                count += 1
            }
        } catch {
            for (file, before, _) in changes.prefix(count).reversed() { try before.write(to: file, options: .atomic) }
            try renameExclusive(destination, url)
            throw error
        }
    }

    func perform(using move: (URL) throws -> Void) throws {
        let fresh = try FolderTarget(id)
        guard fresh.url.path == url.path, fresh.identity.isEqual(identity) else {
            throw Failure(InterfaceLanguage.current("文件夹已被替换，请重新选择。", "The folder was replaced. Select it again."))
        }
        try move(fresh.url)
    }
}

/// Validate the file identity before moving a note or confirming removal.
struct NoteTarget {
    let entry: Entry
    let title: String
    let target: URL
    private let identity: NSObject
    var bundle: Bool { entry.status != "markdown" }

    init(_ entry: Entry) throws {
        self.entry = entry
        target = entry.status == "markdown" ? entry.original : entry.original.deletingLastPathComponent()
        identity = try Self.validate(entry, target)
        title = JournalPreview(entry).title
    }

    private static func validate(_ entry: Entry, _ target: URL) throws -> NSObject {
        let root = try NoteFolder.available(Entry.root)
        // Use a fresh URL so Foundation cannot reuse the directory enumerator's cached values.
        let current = URL(fileURLWithPath: target.path)
        let info = try current.resourceValues(forKeys: [.fileResourceIdentifierKey, .isRegularFileKey, .isDirectoryKey])
        guard let identity = info.fileResourceIdentifier as? NSObject,
              current.pathComponents.count > root.pathComponents.count,
              current.pathComponents.starts(with: root.pathComponents),
              current.path == root.appending(path: entry.id).path,
              current.resolvingSymlinksInPath().path == current.path,
              entry.status == "markdown"
                ? info.isRegularFile == true && current.pathExtension.lowercased() == "md"
                : info.isDirectory == true && Entry.isRecordingFolder(current) else {
            throw Failure(InterfaceLanguage.current("笔记位置已变化，请重新选择。", "The note moved. Select it again."))
        }
        return identity
    }

    func perform(using move: (URL) throws -> Void) throws {
        guard try Self.validate(entry, target).isEqual(identity) else {
            throw Failure(InterfaceLanguage.current("笔记已被替换，请重新选择。", "The note was replaced. Select it again."))
        }
        let lock = try entry.lock()
        let audio = bundle && Entry.files.fileExists(atPath: entry.audio.path) ? try entry.lock(recording: true) : nil
        try withExtendedLifetime((lock, audio)) { try move(target) }
    }
}
