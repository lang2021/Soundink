import SwiftUI
import UniformTypeIdentifiers

enum DiaryAction: Equatable {
    case shortcuts, newRecording, recent, reload, format(MarkdownAction), zoom(Int)
    case library, find, replace, plain, export, list, settings, save, pin, source
}

@MainActor
final class LibrarySearch: ObservableObject {
    @Published var showing = false
    @Published var query = ""
    @Published var hits = Set<String>()
    @Published var searching = false
    @Published var focus = 0
    @Published var listFocus = 0
    @Published private(set) var pinned: Set<String>
    private let defaults: UserDefaults
    @Published var recentOnly = false
    @Published private(set) var recentIDs: [String]
    private var folder: String
    private var key: String { "pinned:" + folder }
    private var recentKey: String { "recent:" + folder }

    func useFolder(_ url: URL) {
        close()
        recentOnly = false
        folder = url.standardizedFileURL.path
        pinned = Set(defaults.stringArray(forKey: key) ?? [])
        recentIDs = defaults.stringArray(forKey: recentKey) ?? []
    }

    func opened(_ id: String) {
        guard recentIDs.first != id else { return }
        recentIDs = [id] + recentIDs.filter { $0 != id }
        defaults.set(recentIDs, forKey: recentKey)
    }

    init(defaults: UserDefaults = .standard, root: URL = Entry.root) {
        self.defaults = defaults
        recentIDs = defaults.stringArray(forKey: "recent:" + root.standardizedFileURL.path) ?? []
        folder = root.standardizedFileURL.path
        pinned = Set(defaults.stringArray(forKey: "pinned:" + root.standardizedFileURL.path) ?? [])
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
        let rows = query.isEmpty ? entries : entries.filter { hits.contains($0.id) }
        if recentOnly {
            let lookup = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            return recentIDs.compactMap { lookup[$0] }
        }
        return rows.filter { pinned.contains($0.id) } + rows.filter { !pinned.contains($0.id) }
    }

    nonisolated static func matches(_ query: String, in entries: [Entry]) async -> Set<String> {
        var results = Set<String>()
        for entry in entries {
            if Task.isCancelled { break }
            if entry.started.localizedCaseInsensitiveContains(query) || entry.id.localizedCaseInsensitiveContains(query)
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

enum JournalOutput {
    static func plain(_ markdown: String) -> String {
        let marker = try! NSRegularExpression(pattern: #"^\s*(?:>\s*)*(?:#{1,6}\s+|[-*+]\s+|\d+[.)]\s+)?"#)
        var fenced = false
        let text = AudioReference(markdown)?.removing(from: markdown) ?? markdown
        return text.components(separatedBy: "\n").compactMap { line -> String? in
            if line.hasPrefix("```") { fenced.toggle(); return nil }
            if fenced { return line }
            let body = marker.stringByReplacingMatches(in: line, range: NSRange(line.startIndex..., in: line),
                                                       withTemplate: "")
            guard let formatted = try? AttributedString(markdown: body, options: .init(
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

    @MainActor
    static func export(_ markdown: String, from source: URL, started: String, window: NSWindow, error: @escaping (String) -> Void) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = filename(markdown, started: started)
        panel.prompt = "导出"
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            do { try write(AudioReference.relocated(markdown, from: source, to: url), to: url) }
            catch let failure { error(failure.localizedDescription) }
        }
    }
}
