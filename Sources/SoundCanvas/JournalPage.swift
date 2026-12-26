import Foundation

/// A reversible view of a recording. The timestamp stays in the source even
/// when the visible heading is edited. Never rewrite a document just to view it.
struct JournalPage {
    let original: String
    let text: String
    let title: String
    let summary: String
    let showsHeading: Bool
    private let metadata: String
    private let explicitTitle: Bool
    private let insertedBreak: Bool

    init(markdown: String, started: String) {
        original = markdown
        let stamp = "# " + started
        var body = markdown[...]
        if body == stamp || body.hasPrefix(stamp + "\n") {
            body = body.dropFirst(stamp.count).drop(while: \.isNewline)
        }
        metadata = String(markdown[..<body.startIndex])
        explicitTitle = body.hasPrefix("# ")
        if explicitTitle { body = body.dropFirst(2) }
        let line = body.prefix(while: { !$0.isNewline })
        let end = line.indices.first { i in
            if "。！？!?；".contains(line[i]) { return true }
            let next = line.index(after: i)
            return line[i] == "." && (next == line.endIndex || line[next].isWhitespace)
        }
        var split = end.map { line.index(after: $0) } ?? line.endIndex
        if !explicitTitle, line[..<split].count > 42,
           let pause = line.prefix(42).lastIndex(where: { "，,：:".contains($0) }) {
            split = line.index(after: pause)
        }
        showsHeading = explicitTitle || line[..<split].count <= 42
        insertedBreak = !explicitTitle && split < line.endIndex
        let heading = explicitTitle ? line : line[..<split]
        let tail = body[heading.endIndex...]
        title = String(heading)
        text = title + (insertedBreak ? "\n" : "") + tail
        let preview = showsHeading ? tail : body.dropFirst(24)
        summary = preview.prefix(240).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    func markdown(for edited: String) -> String {
        if edited == text { return original }
        let first = edited.prefix(while: { !$0.isNewline })
        if !showsHeading { return metadata + edited }
        if !explicitTitle && first == title {
            if insertedBreak && first.endIndex != edited.endIndex {
                return metadata + title + edited[edited.index(after: first.endIndex)...]
            }
            return metadata + edited
        }
        let separator = metadata.isEmpty || metadata.hasSuffix("\n") ? "" : "\n\n"
        let formatted = first.range(of: #"^(#{1,6} |[-+>] |\d+\. |---$|\| |\x60{3}|\$\$)"#,
                                    options: .regularExpression) != nil
        let marker = first.isEmpty || formatted ? "" : "# "
        return metadata + separator + marker + edited
    }
}

struct JournalPreview {
    let title: String
    let detail: String

    init(_ entry: Entry) {
        guard let url = entry.current, let file = try? FileHandle(forReadingFrom: url) else {
            title = entry.started
            detail = entry.status == "audio" ? "待转录" : "无法读取"
            return
        }
        defer { try? file.close() }
        let data = (try? file.read(upToCount: 8192)) ?? Data()
        let page = JournalPage(markdown: String(decoding: data, as: UTF8.self), started: entry.started)
        title = page.title.isEmpty ? entry.started : String(page.title.prefix(page.showsHeading ? 100 : 24))
        detail = String(page.summary.prefix(100))
    }
}

extension Entry {
    var shortTime: String {
        let parts = started.split(separator: " ")
        guard parts.count == 3 else { return started }
        let day = parts[0].split(separator: "年").last ?? parts[0]
        return day + " " + parts[2].prefix(5)
    }

    func document() throws -> DocumentSheet {
        let versions = try revisions()
        guard let base = versions.last else { throw Failure("无法读取稿件") }
        return DocumentSheet(entry: self, versions: versions, base: base, text: try base.read())
    }
}

@MainActor
final class JournalEditor: ObservableObject {
    @Published private(set) var document: DocumentSheet?
    @Published private(set) var page: JournalPage?
    @Published private(set) var raw = false
    @Published private(set) var editing = false
    @Published var saveError: String?
    @Published var draft = "" {
        didSet {
            if saveError != nil && oldValue != draft { saveError = nil }
        }
    }
    var dirty: Bool { editing && draft != page?.text }

    func open(_ entry: Entry?, raw: Bool = false) throws {
        guard !editing else { throw Failure("请先保存当前修改。") }
        document = nil
        page = nil
        self.raw = false
        guard let entry, entry.status != "audio" else { return }
        let doc = try entry.document()
        let content = raw ? try entry.read(raw: true) : doc.text
        self.raw = raw
        document = doc
        page = JournalPage(markdown: content, started: entry.started)
    }

    func edit() {
        guard let page, !raw, !editing else { return }
        draft = page.text
        editing = true
    }

    func cancel() {
        saveError = nil
        editing = false
        draft = ""
    }

    func save() throws {
        guard editing, let document, let page else { return }
        if dirty {
            guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw Failure("稿件不能为空，仍可继续编辑或取消。")
            }
            try document.entry.revise(page.markdown(for: draft), basedOn: document.base, expected: document.text)
        }
        cancel()
    }
}
