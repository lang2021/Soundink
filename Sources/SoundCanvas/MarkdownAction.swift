import AppKit

/// The toolbar receives command names only. The active editor owns its selection and undo history.
enum MarkdownAction: String, CaseIterable {
    case bold, italic, strike, h1, h2, h3, h4, bullet, ordered, task, quote
    case code, block, math, rule, link, wiki, image, table

    private var markers: (String, String)? {
        switch self {
        case .bold: ("**", "**")
        case .italic: ("_", "_")
        case .strike: ("~~", "~~")
        case .code: ("`", "`")
        case .wiki: ("[[", "]]")
        case .block: ("```\n", "\n```")
        case .math: ("$$\n", "\n$$")
        default: nil
        }
    }

    private func prefix(_ index: Int) -> String? {
        switch self {
        case .h1: "# "
        case .h2: "## "
        case .h3: "### "
        case .h4: "#### "
        case .bullet: "- "
        case .ordered: "\(index + 1). "
        case .task: "- [ ] "
        case .quote: "> "
        default: nil
        }
    }

    private static let blockPrefix = try! NSRegularExpression(pattern: #"^(#{1,6} |- \[[ xX]\] |- |\d+\. |> )"#)

    private static func prefix(in line: NSString) -> (MarkdownAction?, Int) {
        let span = blockPrefix.rangeOfFirstMatch(in: line as String, range: NSRange(location: 0, length: line.length))
        guard span.length > 0 else { return (nil, 0) }
        let value = line.substring(with: span)
        if value.first?.isNumber == true { return (.ordered, span.length) }
        if value.hasPrefix("- [") { return (.task, span.length) }
        return (allCases.first { $0.prefix(0) == value }, span.length)
    }

    private func surrounds(_ source: NSString, _ range: NSRange) -> Bool {
        guard let (before, after) = markers else { return false }
        let start = range.location - before.utf16.count
        let end = NSMaxRange(range)
        return start >= 0 && end + after.utf16.count <= source.length &&
            source.substring(with: NSRange(location: start, length: before.utf16.count)) == before &&
            source.substring(with: NSRange(location: end, length: after.utf16.count)) == after
    }

    static func active(in string: String, selection: NSRange) -> [String] {
        let source = string as NSString
        guard selection.location != NSNotFound, NSMaxRange(selection) <= source.length else { return [] }
        var result = allCases.filter { $0.surrounds(source, selection) }.map(\.rawValue)
        let line = source.lineRange(for: NSRange(location: selection.location, length: 0))
        let head = source.substring(with: NSRange(location: line.location, length: min(20, line.length)))
        if let action = prefix(in: head as NSString).0 { result.append(action.rawValue) }
        return result
    }

    struct Edit {
        let range: NSRange
        let text: String
        let selection: NSRange
    }

    func edit(_ string: String, selection: NSRange, rows: Int = 3, cols: Int = 3) -> Edit {
        let source = string as NSString
        let selected = source.substring(with: selection)
        func replace(_ range: NSRange, _ text: String, offset: Int, length: Int) -> Edit {
            Edit(range: range, text: text, selection: NSRange(location: range.location + offset, length: length))
        }
        if let (left, right) = markers {
            if surrounds(source, selection) {
                let range = NSRange(location: selection.location - left.utf16.count,
                                    length: selection.length + left.utf16.count + right.utf16.count)
                return replace(range, selected, offset: 0, length: selection.length)
            }
            let newline = (self == .block || self == .math) && selection.location > 0 &&
                source.character(at: selection.location - 1) != 10 ? "\n" : ""
            let suffix = (self == .block || self == .math) && NSMaxRange(selection) < source.length &&
                source.character(at: NSMaxRange(selection)) != 10 ? "\n" : ""
            return replace(selection, newline + left + selected + right + suffix,
                           offset: newline.utf16.count + left.utf16.count, length: selection.length)
        }
        if prefix(0) != nil {
            var range = source.lineRange(for: selection)
            if range.length > 0 && source.character(at: NSMaxRange(range) - 1) == 10 { range.length -= 1 }
            let lines = source.substring(with: range).components(separatedBy: "\n")
            let old = lines.map { Self.prefix(in: $0 as NSString) }
            let skip = lines.map { lines.count > 1 && $0.trimmingCharacters(in: .whitespaces).isEmpty }
            let remove = lines.indices.allSatisfy { skip[$0] || old[$0].0 == self }
            var item = 0
            let updated = lines.enumerated().map { i, line in
                if skip[i] { return line }
                let content = (line as NSString).substring(from: old[i].1)
                defer { item += 1 }
                return (remove ? "" : prefix(item)!) + content
            }.joined(separator: "\n")
            if selection.length == 0 {
                let column = max(0, selection.location - range.location - old[0].1)
                let offset = column + (remove ? 0 : prefix(0)!.utf16.count)
                return replace(range, updated, offset: min(offset, updated.utf16.count), length: 0)
            }
            return replace(range, updated, offset: 0, length: updated.utf16.count)
        }
        if self == .link || self == .image {
            let label = selected.isEmpty ? (self == .image ? "图片" : "链接") : selected
            let start = (self == .image ? "!" : "") + "[" + label + "]("
            let url = self == .image ? "图片路径" : "https://"
            return replace(selection, start + url + ")", offset: start.utf16.count, length: url.utf16.count)
        }
        // Insert blocks after the selection. Never discard selected diary text.
        let index = NSMaxRange(selection)
        let padding = index == 0 || source.character(at: index - 1) == 10 ? "" : "\n\n"
        var block = "---\n\n"
        var offset = block.utf16.count
        if self == .table {
            let columns = min(5, max(1, cols))
            let headings = (1...columns).map { "列\($0)" }.joined(separator: " | ")
            let separator = String(repeating: " --- |", count: columns)
            let body = String(repeating: "  |", count: columns)
            block = "| \(headings) |\n|\(separator)\n" +
                String(repeating: "|\(body)\n", count: min(5, max(1, rows)) - 1) + "\n"
            offset = 2
        }
        return replace(NSRange(location: index, length: 0), padding + block,
                       offset: padding.utf16.count + offset, length: self == .table ? 2 : 0)
    }

    @MainActor
    func apply(to text: NSTextView, editor: JournalEditor, rows: Int = 3, cols: Int = 3) {
        guard !editor.raw, !editor.sourceMode, editor.page != nil, !text.hasMarkedText(),
              text.string == (editor.editing ? editor.draft : editor.page?.text) else { return }
        let selection = text.selectedRange()
        guard selection.location != NSNotFound else { return }
        let edit = edit(text.string, selection: selection, rows: rows, cols: cols)
        if !editor.editing { editor.edit() }
        text.isEditable = true
        text.window?.makeFirstResponder(text)
        text.breakUndoCoalescing()
        text.insertText(edit.text, replacementRange: edit.range)
        text.breakUndoCoalescing()
        text.setSelectedRange(edit.selection)
        text.scrollRangeToVisible(edit.selection)
    }
}
