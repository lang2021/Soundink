import Foundation

/// A reversible view of a recording. The timestamp stays in the source even
/// when the visible heading is edited. Never rewrite a document just to view it.
struct JournalPage {
    let original: String
    let references: [AudioReference]
    private let hidden: [NSRange]
    let text: String
    let title: String
    let summary: String
    let showsHeading: Bool
    private let metadata: String
    private let explicitTitle: Bool
    private let insertedBreak: Bool

    init(markdown: String, started: String, standalone: Bool = false) {
        original = markdown
        references = AudioReference.all(in: markdown)
        hidden = references.map { NSRange($0.block, in: markdown) }
        let markdown = AudioReference.removing(references, from: markdown)
        if standalone {
            // Loose Markdown can start with YAML or plain text. Do not synthesize a heading.
            metadata = ""
            explicitTitle = false
            insertedBreak = false
            showsHeading = false
            text = markdown
            title = ""
            summary = String(markdown.prefix(100))
            return
        }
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
        // Never insert a display-only line break inside a color tag or highlight.
        let marked = line.contains("<span style=") || line.contains("==")
        if marked { split = line.endIndex }
        if !marked, !explicitTitle, line[..<split].count > 42,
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

    // The normal view hides the timestamp and first heading marker, and may split
    // the opening sentence. Map NSTextView's UTF-16 selection across those edits.
    func mappedSelection(_ selection: NSRange, toSource: Bool) -> NSRange {
        let prefix = metadata.utf16.count + (explicitTitle ? 2 : 0)
        let split = title.utf16.count
        func map(_ index: Int) -> Int {
            var position = index
            if !toSource {
                for range in hidden where index > range.location {
                    position -= min(index - range.location, range.length)
                }
            }
            let offset = toSource ? position : max(0, position - prefix)
            let adjustment = insertedBreak && offset > split ? 1 : 0
            guard toSource else { return min(text.utf16.count, offset + adjustment) }
            var source = prefix + offset - adjustment
            for range in hidden where source >= range.location { source += range.length }
            return min(original.utf16.count, source)
        }
        guard selection.location != NSNotFound else { return .init() }
        let start = map(selection.location)
        return NSRange(location: start, length: map(NSMaxRange(selection)) - start)
    }

    // The original rich serializer separates headings with a blank line. Undo
    // only the separator synthesized for a recording's display-only title.
    func referenceDraft(_ draft: String) -> String {
        guard showsHeading else { return draft }
        var result = draft
        if insertedBreak && result.hasPrefix(title + "\n\n") {
            result.remove(at: result.index(result.startIndex, offsetBy: title.count + 1))
        }
        if text.hasSuffix("\n") && !result.hasSuffix("\n") { result += "\n" }
        return result
    }

    func markdown(for edited: String) -> String {
        if edited == text { return original }
        let updated = formattedBody(edited)
        guard !references.isEmpty else { return updated }
        let stripped = AudioReference.removing(references, from: original)
        let sharedStart = zip(stripped, updated).prefix { $0 == $1 }.count
        let sharedEnd = zip(stripped.reversed(), updated.reversed()).prefix { $0 == $1 }.count
        let length = stripped.count
        let newLength = updated.count
        var offset = 0
        var cursor = original.startIndex
        var last = 0
        var output = ""
        var next = updated.startIndex
        for reference in references {
            offset += original.distance(from: cursor, to: reference.block.lowerBound)
            cursor = reference.block.upperBound
            let block = original[reference.block]
            // Keep unchanged boundaries. If both sides changed, keep the card
            // outside the edited block and preserve the order of all links.
            var anchor = metadata.count
            if offset <= sharedStart { anchor = offset }
            else if length - offset <= sharedEnd { anchor = newLength - (length - offset) }
            anchor = max(last, anchor)
            let index = updated.index(next, offsetBy: anchor - last)
            output += updated[next..<index]
            if !output.isEmpty && output.last?.isNewline != true { output += "\n" }
            output += block
            if index != updated.endIndex && block.last?.isNewline != true { output += "\n\n" }
            next = index
            last = anchor
        }
        return output + updated[next...]
    }

    private func formattedBody(_ edited: String) -> String {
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
    let hasRecording: Bool
    let title: String
    let detail: String

    init(_ entry: Entry) {
        self.init(entry, titleOnly: false)
    }

    static func title(for entry: Entry) -> String {
        JournalPreview(entry, titleOnly: true).title
    }

    private init(_ entry: Entry, titleOnly: Bool) {
        guard let url = entry.current, let file = try? FileHandle(forReadingFrom: url) else {
            hasRecording = entry.status == "audio"
            title = entry.recordingTitle ?? entry.started
            detail = entry.status == "audio" ? "待转录" : "无法读取"
            return
        }
        defer { try? file.close() }
        let data = (try? file.read(upToCount: 8192)) ?? Data()
        let standalone = entry.status == "markdown"
        let page = JournalPage(markdown: String(decoding: data, as: UTF8.self), started: entry.started,
                               standalone: standalone)
        // A later recording can be appended beyond the short preview.
        if titleOnly {
            hasRecording = false
        } else if !page.references.isEmpty {
            hasRecording = true
        } else if data.count == 8192, let source = try? entry.read() {
            hasRecording = AudioReference(source) != nil || entry.hasLegacyRecording(source)
        } else {
            hasRecording = entry.hasLegacyRecording(page.original)
        }
        var body = standalone ? page.text : page.summary
        if standalone {
            let filename = url.deletingPathExtension().lastPathComponent
            let yaml = #"^\uFEFF?---[ \t]*\r?\n(?:[\s\S]*?\r?\n)?---[ \t]*(?:\r?\n|$)"#
            body = body.replacingOccurrences(of: yaml, with: "", options: .regularExpression)
            var heading = ""
            var prose = [String]()
            var fence: Character?
            for raw in body.split(whereSeparator: \.isNewline) {
                let line = raw.trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("\u{60}\u{60}\u{60}") || line.hasPrefix("~~~") {
                    if fence == nil { fence = line.first }
                    else if fence == line.first { fence = nil }
                    continue
                }
                guard fence == nil, !line.hasPrefix("!["), !line.hasPrefix("<!--"),
                      line.range(of: #"^(?:-\s*){3,}$|^(?:\*\s*){3,}$|^(?:_\s*){3,}$"#, options: .regularExpression) == nil else { continue }
                if line.hasPrefix("# ") {
                    let value = JournalOutput.plain(String(line.dropFirst(2))).trimmingCharacters(in: .whitespaces)
                    if heading.isEmpty, !value.isEmpty, !["原文", "正文", "Original"].contains(value) { heading = value }
                } else if !line.hasPrefix("#") { prose.append(line) }
            }
            let manual = UserDefaults.standard.bool(forKey: "manualTitle:" + entry.original.path)
            title = manual || heading.isEmpty ? filename : String(heading.prefix(100))
            body = prose.filter { $0 != heading && $0 != filename }.joined(separator: "\n")
        } else {
            let visibleTitle = JournalOutput.unmarked(page.title)
            title = entry.recordingTitle ?? (visibleTitle.isEmpty ? entry.started : String(visibleTitle.prefix(page.showsHeading ? 100 : 24)))
        }
        guard !titleOnly else {
            detail = ""
            return
        }
        let preview = JournalOutput.plain(String(body.prefix(320)))
        detail = String(preview.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(100))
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
        return DocumentSheet(entry: self, versions: versions, base: base, text: try String(contentsOf:base.id,encoding:.utf8))
    }
}

@MainActor
final class JournalEditor: ObservableObject {
    @Published private(set) var document: DocumentSheet?
    @Published private(set) var page: JournalPage?
    enum Attachment: Equatable { case none, available(URL), unavailable }
    private(set) var attachments: [Attachment] = []
    var attachment: Attachment { attachments.first ?? .none }
    @Published private(set) var raw = false
    @Published private(set) var sourceMode = false
    @Published private(set) var editing = false
    @Published var representationError: String?
    @Published var saveError: String?
    @Published var draft = "" {
        didSet {
            if saveError != nil && oldValue != draft { saveError = nil }
        }
    }
    var displayedText: String? { sourceMode ? page?.original : page?.text }
    private var checkpoint: String?
    var hasCheckpoint: Bool { checkpoint != nil }
    var dirty: Bool { editing && draft != (checkpoint ?? displayedText) }

    func toggleSource() {
        guard page != nil, !raw, !editing else { return }
        sourceMode.toggle()
    }

    func open(_ entry: Entry?, raw: Bool = false, root: URL = Entry.root) throws {
        guard !editing else { throw Failure("请先保存当前修改。") }
        if raw || document?.entry.id != entry?.id { sourceMode = false }
        document = nil
        page = nil
        attachments = []
        self.raw = false
        guard let entry, entry.status != "audio" else { return }
        let doc = try entry.document()
        let content = raw ? try entry.read(raw: true) : doc.text
        self.raw = raw || entry.isArchivedMarkdown
        document = doc
        let opened = JournalPage(markdown: content, started: entry.started, standalone: entry.status == "markdown")
        if !opened.references.isEmpty {
            attachments = opened.references.map { ref in
                let fileRoot = entry.isExternal ? entry.original.deletingLastPathComponent() : root
                let url = ref.resolve(from: raw ? entry.original : doc.base.id, in: fileRoot)
                return url.map(Attachment.available) ?? .unavailable
            }
        } else if entry.status != "markdown" {
            // A pre-reference original still has a companion WAV. Never bring
            // the player back after an explicit link was deleted in source.
            let original = raw || doc.base.id == entry.original ? content : try entry.read(raw: true)
            if entry.hasLegacyRecording(original) {
                attachments = [AudioReference.localFile(entry.audio, in: root).map(Attachment.available) ?? .unavailable]
            }
        }
        page = opened
    }

    func edit() {
        guard let displayedText, !raw, !editing else { return }
        draft = displayedText
        editing = true
    }

    func cancel() {
        checkpoint = nil
        representationError = nil
        saveError = nil
        editing = false
        draft = ""
    }

    func save(keepEditing: Bool = false) throws {
        if let representationError { throw Failure(representationError) }
        guard editing, let document, let page else { return }
        if dirty {
            guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw Failure("稿件不能为空，仍可继续编辑或取消。")
            }
            let markdown = sourceMode ? draft : page.markdown(for: draft)
            try document.entry.revise(markdown, basedOn: document.base, expected: document.text,
                                      continuing: checkpoint != nil)
            if keepEditing {
                let entry = document.entry
                let fresh = entry.status == "markdown"
                    ? try Entry(markdown: entry.original, relativeID: entry.id)
                    : try Entry(entry.original.deletingLastPathComponent())
                let updated = try fresh.document()
                self.document = updated
                self.page = JournalPage(markdown: updated.text, started: entry.started,
                                   standalone: entry.status == "markdown")
                checkpoint = draft
            }
        }
        if !keepEditing { cancel() }
    }
}
