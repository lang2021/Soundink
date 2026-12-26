import AppKit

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
