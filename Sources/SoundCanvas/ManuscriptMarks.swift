import AppKit
import ImageIO

/// Foundation supplies Markdown semantics. Only decorate verified source ranges:
/// no HTML load, document conversion, or serialization on the editing path.
@MainActor
enum ManuscriptMarks {
    static let delimiter = NSAttributedString.Key("SoundCanvas.markdownDelimiter")
    private static let ornament = NSAttributedString.Key("SoundCanvas.blockMarker")
    private static let heading = try! NSRegularExpression(pattern: #"^ {0,3}#{1,6}(?:[ \t]+|$)"#)
    private static let closing = try! NSRegularExpression(pattern: #"[ \t]+#+[ \t]*$"#)
    private static let quote = try! NSRegularExpression(pattern: #"^ {0,3}(?:>[ \t]?)+"#)
    private static let item = try! NSRegularExpression(pattern: #"^([ \t]*)([-+*]|\d{1,9}[.)])[ \t]+(?:\[([ xX])\][ \t]+)?"#)
    private static let fence = try! NSRegularExpression(pattern: #"^ {0,3}(\x60{3,}|~{3,})"#)
    private static let link = try! NSRegularExpression(pattern: #"\[([^\[\]\r\n]+)\]\((?:[^()\r\n]|\([^()\r\n]*\))*\)"#)

    static func apply(to storage: NSMutableAttributedString, style: ReadingStyle, ink: NSColor, editingAt caret: Int? = nil) {
        let string = storage.string
        guard !string.isEmpty, let parsed = try? AttributedString(markdown: string, options:
            .init(appliesSourcePositionAttributes: true)) else { return }
        let source = string as NSString
        let markerFont = JournalFonts.base(style, size: style.pointSize, heading: false)
        let mono = NSFont.monospacedSystemFont(ofSize: style.pointSize * 0.875, weight: .medium)
        let code: [NSAttributedString.Key: Any] = [.font: mono, .backgroundColor: ink.withAlphaComponent(0.07)]
        func hide(_ range: NSRange) {
            if range.length > 0 { storage.addAttribute(delimiter, value: true, range: range) }
        }
        func strong(_ range: NSRange, _ size: CGFloat) {
            storage.addAttribute(.font, value: JournalFonts.base(style, size: size, heading: true), range: range)
            JournalFonts.applyChinese(to: storage, range: range, style: style, size: size, heading: true)
        }
        func block(_ line: NSRange, _ intent: PresentationIntent) -> NSRange {
            var content = line
            var indent: CGFloat = 0
            var level: Int?
            for component in intent.components.reversed() {
                switch component.kind {
                case .blockQuote:
                    guard let prefix = quote.firstMatch(in: string, range: content)?.range else { continue }
                    hide(prefix)
                    indent += style.pointSize
                    storage.addAttribute(ornament, value: "quote", range: prefix)
                    storage.addAttribute(.foregroundColor, value: ink.withAlphaComponent(0.68), range: line)
                    content = NSRange(location: NSMaxRange(prefix), length: NSMaxRange(line) - NSMaxRange(prefix))
                case .listItem:
                    guard let match = item.firstMatch(in: string, range: content) else { continue }
                    let prefix = match.range
                    let token = source.substring(with: match.range(at: 2))
                    let task = match.range(at: 3)
                    var marker = token.count == 1 ? "•" : token
                    if task.location != NSNotFound { marker = source.substring(with: task) == " " ? "□" : "☑" }
                    let width = marker.size(withAttributes: [.font: markerFont]).width
                    indent += max(style.pointSize * 1.5, width + style.pointSize * 0.5)
                        + style.pointSize * CGFloat(match.range(at: 1).length) * 0.5
                    hide(prefix)
                    storage.addAttribute(ornament, value: marker, range: prefix)
                    content = NSRange(location: NSMaxRange(prefix), length: NSMaxRange(line) - NSMaxRange(prefix))
                case .header(let depth):
                    level = depth
                    strong(line, style.headingSize(depth))
                    if let prefix = heading.firstMatch(in: string, range: content)?.range {
                        hide(prefix)
                        content = NSRange(location: NSMaxRange(prefix), length: NSMaxRange(line) - NSMaxRange(prefix))
                        if let suffix = closing.firstMatch(in: string, range: content)?.range {
                            hide(suffix)
                            content.length -= suffix.length
                        }
                    }
                case .tableHeaderRow:
                    strong(line, style.pointSize)
                default: break
                }
            }
            if level != nil || indent > 0 {
                let paragraph = JournalFonts.paragraph(style, level: level).mutableCopy() as! NSMutableParagraphStyle
                if let level, line.location > 0 {
                    let top = style.headingSize(level) * (level == 4 ? 1.25 : level > 4 ? 0.5 : 1)
                    let previous = source.lineRange(for: NSRange(location: line.location - 1, length: 0))
                    let blank = previous.length <= 2 && source.substring(with: previous).allSatisfy(\.isNewline)
                    paragraph.paragraphSpacingBefore = max(0, top - (blank ? style.paragraphGap : 0))
                }
                paragraph.firstLineHeadIndent = indent
                paragraph.headIndent = indent
                storage.addAttribute(.paragraphStyle, value: paragraph, range: line)
            }
            return content
        }

        var contentEnd = -1
        var end = 0
        var previous: InlinePresentationIntent = []
        func hideSyntax(until next: Int, beside intent: InlinePresentationIntent) {
            guard end < next, !intent.isEmpty else { return }
            let gap = NSRange(location: end, length: next - end)
            let marks = source.substring(with: gap)
            guard marks.allSatisfy({ "*_~`".contains($0) }) else { return }
            hide(gap)
        }
        for run in parsed.runs {
            // Range<String.Index> includes the last code point, even for CJK and emoji.
            guard let position = run.markdownSourcePosition, let indices = Range<String.Index>(position, in: string),
                  let intent = run.presentationIntent else { continue }
            let span = NSRange(indices, in: string)
            guard span.length > 0, NSMaxRange(span) <= source.length else { continue }
            if span.location > contentEnd {
                hideSyntax(until: contentEnd, beside: previous)
                previous = []
            }
            if case .codeBlock = intent.components.first?.kind {
                storage.addAttributes(code, range: span)
                let first = source.lineRange(for: NSRange(location: span.location, length: 0))
                if let open = fence.firstMatch(in: string, range: first) {
                    let last = source.lineRange(for: NSRange(location: NSMaxRange(span) - 1, length: 0))
                    let marker = source.substring(with: open.range(at: 1))
                    hide(NSRange(location: first.location, length: source.substring(with: first).prefix(while: { !$0.isNewline }).utf16.count))
                    let tail = source.substring(with: last).trimmingCharacters(in: .whitespacesAndNewlines)
                    if last != first, tail.hasPrefix(marker), tail.allSatisfy({ $0 == marker.first }) {
                        hide(NSRange(location: last.location, length: NSMaxRange(span) - last.location))
                    }
                }
                contentEnd = NSMaxRange(span) - 1
                end = NSMaxRange(span)
                continue
            }
            var start = 0, finish = 0
            source.getLineStart(&start, end: nil, contentsEnd: &finish, for: NSRange(location: span.location, length: 0))
            let line = NSRange(location: start, length: finish - start)
            if start > contentEnd {
                let content = block(line, intent)
                contentEnd = NSMaxRange(content)
                end = content.location
            }
            let inline = run.inlinePresentationIntent ?? []
            hideSyntax(until: span.location, beside: previous.union(inline))
            previous = inline
            end = NSMaxRange(span)
            if inline.contains(.code) { storage.addAttributes(code, range: span) }
            if inline.contains(.stronglyEmphasized) {
                let size = (storage.attribute(.font, at: span.location, effectiveRange: nil) as? NSFont)?.pointSize
                strong(span, size ?? style.pointSize)
            }
            if inline.contains(.emphasized) { storage.addAttribute(.obliqueness, value: 0.18, range: span) }
            if inline.contains(.strikethrough) {
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: span)
            }
            if run.link != nil {
                storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: span)
                // Let the URL stay visible while the user fills in the toolbar's link template.
                if span.location > start, let match = link.firstMatch(in: string, options: .anchored,
                    range: NSRange(location: span.location - 1, length: max(0, finish - span.location + 1))),
                   match.range(at: 1) == span, !(caret.map { $0 > end && $0 < NSMaxRange(match.range) } ?? false),
                   !source.substring(with: match.range).hasSuffix("](https://)") {
                    hide(NSRange(location: match.range.location, length: 1))
                    hide(NSRange(location: end, length: NSMaxRange(match.range) - end))
                    end = NSMaxRange(match.range)
                }
            }
        }
        hideSyntax(until: contentEnd, beside: previous)
    }

    static func draw(in text: NSTextView, dirtyRect: NSRect) {
        guard let storage = text.textStorage, let layout = text.layoutManager, let container = text.textContainer else { return }
        let origin = text.textContainerOrigin
        let glyphs = layout.glyphRange(forBoundingRect: dirtyRect.offsetBy(dx: -origin.x, dy: -origin.y), in: container)
        let visible = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        guard visible.length > 0 else { return }
        let source = storage.string as NSString
        let paragraphs = source.paragraphRange(for: visible)
        storage.enumerateAttribute(ornament, in: paragraphs) { value, range, _ in
            guard let marker = value as? String,
                  let font = storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont,
                  let ink = storage.attribute(.foregroundColor, at: range.location, effectiveRange: nil) as? NSColor else { return }
            // A zero-width prefix can belong to the preceding line in TextKit.
            // Position the ornament against the first visible character instead.
            var index = NSMaxRange(range)
            while index < storage.length, storage.attribute(delimiter, at: index, effectiveRange: nil) != nil { index += 1 }
            guard index < storage.length else { return }
            let glyph = layout.glyphIndexForCharacter(at: index)
            let line = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let color = ink.withAlphaComponent(0.55)
            if marker == "quote" {
                ink.withAlphaComponent(0.18).setFill()
                var finish = 0
                source.getLineStart(nil, end: nil, contentsEnd: &finish, for: range)
                let body = NSRange(location: index, length: max(1, finish - index))
                let bounds = layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: body,
                    actualCharacterRange: nil), in: container)
                NSRect(x: origin.x, y: origin.y + bounds.minY, width: 3, height: bounds.height).fill()
            } else {
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                let size = marker.size(withAttributes: attrs)
                let baseline = layout.location(forGlyphAt: glyph)
                let x = origin.x + line.minX + baseline.x - font.pointSize * 0.5 - size.width
                let y = origin.y + line.minY + baseline.y - font.ascender
                marker.draw(at: NSPoint(x: x, y: y), withAttributes: attrs)
            }
        }
    }
}

// Block previews use the original paragraph ranges. No replacement characters
// are inserted, so search, undo, source mode and saves share UTF-16 offsets.
@MainActor
enum ManuscriptBlocks {
    static let key = NSAttributedString.Key("SoundCanvas.preview")
    static let cellText = NSAttributedString.Key("SoundCanvas.cellText")
    enum Kind {
        case rule, separator
        case row([NSAttributedString], [CGFloat], Bool)
        case image(NSImage)
    }

    struct Block {
        let range: NSRange
        let kind: Kind
    }

    nonisolated private static let picture = try! NSRegularExpression(pattern: #"^!\[[^\]\n]*\]\((?:<([^>]+)>|(.+?))(?:\s+"[^"]*")?\)$"#)
    private static let frontmatter = try! NSRegularExpression(pattern: #"^\uFEFF?---[ \t]*\r?\n(?:[\s\S]*?\r?\n)?---[ \t]*(?:\r?\n|$)"#)
    private static let clippedBold = try! NSRegularExpression(pattern: #"\*\*([^\s*][^*\r\n]*?\S)[ \t]+\*\*"#)
    private static let divider = try! NSRegularExpression(pattern: #"^:?-+:?$"#)
    private static let fence = try! NSRegularExpression(pattern: #"^(\x60{3,}|~{3,})"#)

    nonisolated static func picturePath(_ line: String) -> String? {
        let text = line as NSString
        guard let m = picture.firstMatch(in: line, range: NSRange(location: 0, length: text.length)) else { return nil }
        return text.substring(with: m.range(at: m.range(at: 1).location == NSNotFound ? 2 : 1))
    }

    nonisolated static func decode(_ line: String, file: URL) -> CGImage? {
        let file = GitHistory.origin(file)
        guard let raw = picturePath(line) else { return nil }
        guard let path = raw.removingPercentEncoding, !path.contains("\0") else { return nil }
        let parent = file.deletingLastPathComponent()
        let root = Entry.root.standardizedFileURL
        let boundary = file.standardizedFileURL.pathComponents.starts(with: root.pathComponents) ? root : parent
        guard !path.hasPrefix("/"), !path.contains("://"),
              let url = AudioReference.localFile(parent.appending(path: path), in: boundary),
              AudioReference.imageExtensions.contains(url.pathExtension.lowercased()),
              let info = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
              let bytes = info.fileSize, bytes < 64_000_000 else { return nil }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let bitmap = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 1800
              ] as CFDictionary) else { return nil }
        return bitmap
    }

    private static func cells(_ text: String) -> [String] {
        guard text.contains("|") else { return [] }
        var fields = [""]
        var escaped = false
        for c in text {
            if c == "|" && !escaped { fields.append("") }
            else { fields[fields.count - 1].append(c) }
            escaped = c == "\\" && !escaped
        }
        if fields.last == "" { fields.removeLast() }
        if fields.first == "" { fields.removeFirst() }
        return fields.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    static func parse(_ storage: NSMutableAttributedString, style: ReadingStyle, ink: NSColor, image: (String) -> NSImage?) -> [Block] {
        let string = storage.string
        let source = string as NSString
        var blocks = [Block]()
        var location = 0
        if let match = frontmatter.firstMatch(in: string, range: NSRange(location: 0, length: source.length)) {
            location = NSMaxRange(match.range)
            let font = NSFont.monospacedSystemFont(ofSize: style.pointSize * 0.86, weight: .regular)
            let paragraph = NSMutableParagraphStyle()
            paragraph.headIndent = 10
            paragraph.firstLineHeadIndent = 10
            paragraph.minimumLineHeight = ceil(font.pointSize * 1.55)
            paragraph.lineBreakMode = .byCharWrapping
            storage.setAttributes([.font: font, .paragraphStyle: paragraph,
                                   .foregroundColor: ink.withAlphaComponent(0.75),
                                   .backgroundColor: ink.withAlphaComponent(0.055)], range: match.range)
            for pos in [0, location - 1] {
                blocks.append(Block(range: source.lineRange(for: NSRange(location: pos, length: 0)), kind: .separator))
            }
        }
        var lines = [(range: NSRange, text: String)]()
        while location < source.length {
            let range = source.lineRange(for: NSRange(location: location, length: 0))
            lines.append((range, source.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)))
            location = NSMaxRange(range)
        }
        var closing: String?
        var i = 0
        while i < lines.count {
            let (range, line) = lines[i]
            i += 1
            if let marker = closing {
                if line.hasPrefix(marker), line.allSatisfy({ $0 == marker.first }) { closing = nil }
                continue
            }
            if let m = fence.firstMatch(in: line, range: NSRange(location: 0, length: line.utf16.count)) {
                closing = (line as NSString).substring(with: m.range)
                continue
            }
            // Clipped articles can leave a space inside the closing strong
            // marker. Accept this in prose only, never in inline code.
            if line.contains(" **") {
                for match in clippedBold.matches(in: string, range: range) {
                    guard storage.attribute(.backgroundColor, at: match.range.location, effectiveRange: nil) == nil else { continue }
                    let bold = JournalFonts.base(style, size: style.pointSize, heading: true)
                    storage.addAttribute(.font, value: bold, range: match.range(at: 1))
                    for pos in [match.range.location, NSMaxRange(match.range) - 2] {
                        storage.addAttribute(ManuscriptMarks.delimiter, value: true, range: NSRange(location: pos, length: 2))
                    }
                }
            }
            if line.hasPrefix("!["), let preview = image(line) {
                blocks.append(Block(range: range, kind: .image(preview)))
            } else if ["---", "***", "___"].contains(line) {
                blocks.append(Block(range: range, kind: .rule))
            } else if line.contains("|"), i < lines.count {
                let head = cells(line)
                let align = cells(lines[i].text)
                guard !head.isEmpty, head.count == align.count,
                      align.allSatisfy({ divider.firstMatch(in: $0, range: NSRange(location: 0, length: $0.utf16.count)) != nil }) else { continue }
                var rows = [(range, head)]
                let separator = lines[i].range
                i += 1
                while i < lines.count {
                    let fields = cells(lines[i].text)
                    guard fields.count == head.count else { break }
                    rows.append((lines[i].range, fields))
                    i += 1
                }
                let weights = head.indices.map { col in
                    CGFloat(min(32, max(6, rows.map { $0.1[col].count }.max() ?? 0)))
                }
                let fractions = weights.map { $0 / weights.reduce(0, +) }
                for (index, row) in rows.enumerated() {
                    let attributed = row.1.enumerated().map { col, cell -> NSAttributedString in
                        let para = NSMutableParagraphStyle()
                        if align[col].hasSuffix(":") { para.alignment = align[col].hasPrefix(":") ? .center : .right }
                        let font = JournalFonts.base(style, size: style.pointSize * 0.94, heading: index == 0)
                        let rich = (try? AttributedString(markdown: cell, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(cell)
                        let result = NSMutableAttributedString(string: String(rich.characters), attributes: [
                            .font: font, .foregroundColor: ink, .paragraphStyle: para
                        ])
                        var offset = 0
                        for run in rich.runs {
                            let length = String(rich.characters[run.range]).utf16.count
                            if run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
                                result.addAttribute(.font, value: JournalFonts.base(style, size: font.pointSize, heading: true),
                                                    range: NSRange(location: offset, length: length))
                            }
                            offset += length
                        }
                        return result
                    }
                    blocks.append(Block(range: row.0, kind: .row(attributed, fractions, index == 0)))
                    if index == 0 { blocks.append(Block(range: separator, kind: .separator)) }
                }
            }
        }
        return blocks
    }

    private static let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

    static func layout(_ blocks: [Block], in storage: NSMutableAttributedString, width: CGFloat, reveal: Int?) {
        let text = storage.string as NSString
        for (index, block) in blocks.enumerated() where index != reveal && NSMaxRange(block.range) <= storage.length {
            let height: CGFloat
            switch block.kind {
            case .separator: height = 1
            case .rule: height = 18
            case .image(let image):
                height = ceil(min(width, image.size.width) * image.size.height / image.size.width)
            case .row(let cells, let fractions, _):
                height = 14 + max(18, zip(cells, fractions).map { cell, fraction in
                    ceil(cell.boundingRect(with: NSSize(width: max(1, width * fraction - 18), height: .greatestFiniteMagnitude),
                                           options: options).height)
                }.max() ?? 0)
            }
            let paragraph = NSMutableParagraphStyle()
            paragraph.minimumLineHeight = height
            paragraph.maximumLineHeight = height
            var end = 0
            text.getLineStart(nil, end: nil, contentsEnd: &end, for: NSRange(location: block.range.location, length: 0))
            storage.setAttributes([.paragraphStyle: paragraph, .font: NSFont.systemFont(ofSize: 1),
                                   .foregroundColor: NSColor.clear, key: index], range: block.range)
            // Keep a transparent anchor glyph. TextKit can associate a leading
            // null glyph with the preceding paragraph and its line height.
            let anchor = NSMaxRange(text.rangeOfComposedCharacterSequence(at: block.range.location))
            let hidden = NSRange(location: anchor, length: max(0, end - anchor))
            storage.addAttribute(ManuscriptMarks.delimiter, value: true, range: hidden)
            if case .row(let cells, _, _) = block.kind {
                let raw = text.substring(with: block.range) as NSString
                let separators = try! NSRegularExpression(pattern: #"(?<!\\)\|"#)
                let dividers = separators.matches(in: raw as String, range: NSRange(location: 0, length: raw.length))
                let offset = (raw as String).trimmingCharacters(in: .whitespaces).hasPrefix("|") ? 1 : 0
                for (column, cell) in cells.enumerated() {
                    let boundary = column + offset
                    guard boundary <= dividers.count else { break }
                    let start = boundary == 0 ? 0 : NSMaxRange(dividers[boundary - 1].range)
                    let end = boundary < dividers.count ? dividers[boundary].range.location : raw.length
                    let range = raw.range(of: cell.string, options: [], range: NSRange(location: start, length: end - start))
                    if range.location != NSNotFound && range.length > 0 {
                        storage.addAttribute(cellText, value: column, range: NSRange(
                            location: block.range.location + range.location, length: range.length))
                    }
                }
            }
        }
    }

    static func draw(_ blocks: [Block], in text: NSTextView, dirty: NSRect, ink: NSColor) {
        guard !blocks.isEmpty, let storage = text.textStorage, let lm = text.layoutManager, let container = text.textContainer else { return }
        let origin = text.textContainerOrigin
        let glyphs = lm.glyphRange(forBoundingRect: dirty.offsetBy(dx: -origin.x, dy: -origin.y), in: container)
        let visible = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        storage.enumerateAttribute(key, in: visible) { value, _, _ in
            guard let index = value as? Int, blocks.indices.contains(index) else { return }
            let block = blocks[index]
            guard NSMaxRange(block.range) <= storage.length else { return }
            let glyph = lm.glyphIndexForCharacter(at: NSMaxRange(block.range) - 1)
            let line = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let rect = line.offsetBy(dx: origin.x, dy: origin.y)
            ink.withAlphaComponent(0.2).set()
            switch block.kind {
            case .separator: break
            case .rule: NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: 1).fill()
            case .image(let image):
                let width = min(rect.width, image.size.width)
                image.draw(in: NSRect(x: rect.midX - width / 2, y: rect.minY, width: width, height: rect.height),
                           from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            case .row(let cells, let fractions, let header):
                if header { ink.withAlphaComponent(0.06).setFill(); rect.fill() }
                var x = rect.minX
                for (column, pair) in zip(cells, fractions).enumerated() {
                    let (cell, fraction) = pair
                    let box = NSRect(x: x, y: rect.minY, width: rect.width * fraction, height: rect.height)
                    ink.withAlphaComponent(0.18).setStroke()
                    NSBezierPath(rect: box.insetBy(dx: 0.5, dy: 0.5)).stroke()
                    let highlighted = NSMutableAttributedString(attributedString: cell)
                    storage.enumerateAttribute(cellText, in: block.range) { value, range, _ in
                        guard value as? Int == column else { return }
                        for n in 0..<min(cell.length, range.length) {
                            if let color = lm.temporaryAttribute(.backgroundColor, atCharacterIndex: range.location + n, effectiveRange: nil) {
                                highlighted.addAttribute(.backgroundColor, value: color, range: NSRange(location: n, length: 1))
                            }
                        }
                    }
                    highlighted.draw(with: box.insetBy(dx: 9, dy: 6), options: options)
                    x += box.width
                }
            }
        }
    }
}
