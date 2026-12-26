import AppKit

/// Keep source offsets intact for native editing, find, undo and Markdown export.
@MainActor
enum ManuscriptMarks {
    private static let headings = try! NSRegularExpression(pattern: #"(?m)^(#{1,4}) [^\r\n]+"#)
    private static let inline = try! NSRegularExpression(
        pattern: #"(\*\*[^*\r\n]+\*\*|~~[^~\r\n]+~~|\x60[^\x60\r\n]+\x60|(?<![\p{L}\d])_[^_\r\n]+_(?![\p{L}\d]))"#)

    static func apply(to storage: NSMutableAttributedString, style: ReadingStyle, ink: NSColor) {
        let source = storage.string as NSString
        let range = NSRange(location: 0, length: source.length)
        let muted = ink.withAlphaComponent(0.45)
        for match in headings.matches(in: storage.string, range: range) {
            let marker = match.range(at: 1)
            let size = style.pointSize * [1.875, 1.5, 1.25, 1][marker.length - 1]
            storage.addAttributes([.font: JournalFonts.base(style, size: size, heading: true),
                                   .paragraphStyle: JournalFonts.paragraph(style, heading: true)], range: match.range)
            storage.addAttribute(.foregroundColor, value: muted, range: marker)
            JournalFonts.applyChinese(to: storage, range: match.range, style: style, size: size, heading: true)
        }
        for match in inline.matches(in: storage.string, range: range) {
            let span = match.range
            let token = source.character(at: span.location)
            let n = token == 42 || token == 126 ? 2 : 1
            let content = NSRange(location: span.location + n, length: span.length - 2 * n)
            for position in [span.location, NSMaxRange(content)] {
                storage.addAttribute(.foregroundColor, value: muted, range: NSRange(location: position, length: n))
            }
            switch token {
            case 42: // **
                let size = (storage.attribute(.font, at: content.location, effectiveRange: nil) as? NSFont)?.pointSize
                    ?? style.pointSize
                storage.addAttribute(.font, value: JournalFonts.base(style, size: size, heading: true), range: content)
                JournalFonts.applyChinese(to: storage, range: content, style: style, size: size, heading: true)
            case 95: // _
                storage.addAttribute(.obliqueness, value: 0.18, range: content)
            case 126: // ~~
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: content)
            default:
                storage.addAttributes([.font: NSFont.monospacedSystemFont(ofSize: style.pointSize, weight: .regular),
                                       .backgroundColor: ink.withAlphaComponent(0.07)], range: content)
            }
        }
    }
}
