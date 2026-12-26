import AppKit

/// Presentation only. No setting is serialized into a diary or a revision.
struct ReadingStyle: Codable, Equatable {
    enum Family: String, Codable { case sans = "system-sans", serif, monospace }
    enum Direction: String, Codable { case auto, ltr, rtl }
    enum Width: String, Codable, CaseIterable {
        case narrow, normal, wide, full, custom

        var preset: CGFloat? {
            switch self {
            case .narrow: return 540
            case .normal: return 720
            case .wide: return 960
            case .full, .custom: return nil
            }
        }
    }

    var family: Family = .sans
    var chinese = ""
    var size = 16
    var weight = 600
    var lineHeight = 1.6
    var direction: Direction = .auto
    var width: Width = .normal
    var customWidth = 720
    var zoom = 100

    var pointSize: CGFloat { CGFloat(size * zoom) / 100 }
    var maxWidth: CGFloat { width.preset ?? (width == .custom ? CGFloat(customWidth) : .infinity) }

    func validated() -> Self {
        var result = self
        result.size = min(24, max(12, size))
        result.weight = [500, 600, 700, 800].contains(weight) ? weight : 600
        if family == .monospace && result.weight == 500 { result.weight = 600 }
        result.lineHeight = lineHeight.isFinite ? min(2.5, max(1, (lineHeight * 10).rounded() / 10)) : 1.6
        result.customWidth = min(3840, max(480, customWidth))
        result.zoom = min(150, max(70, zoom))
        return result
    }

    mutating func resize(to value: CGFloat) {
        let proposed = min(3840, max(480, value.rounded()))
        if let preset = Width.allCases.first(where: { abs(($0.preset ?? .infinity) - proposed) <= 20 }) {
            width = preset
        } else {
            width = .custom
            customWidth = Int(proposed)
        }
    }
}

@MainActor
final class ReadingPreferences: ObservableObject {
    private let defaults: UserDefaults
    private static let key = "manuscriptTypography"
    @Published private(set) var style: ReadingStyle

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(ReadingStyle.self, from: $0) }
        style = saved?.validated() ?? ReadingStyle()
    }

    func change(_ edit: (inout ReadingStyle) -> Void) {
        var draft = style
        edit(&draft)
        let new = draft.validated()
        guard style != new else { return }
        style = new
        defaults.set(try? JSONEncoder().encode(new), forKey: Self.key)
    }

    func reset() { change { $0 = ReadingStyle() } }
}

@MainActor
enum JournalFonts {
    struct Choice: Encodable {
        let name: String
        let label: String
    }

    static let chineseFamilies: [Choice] = {
        let manager = NSFontManager.shared
        return manager.availableFontFamilies.compactMap { family -> Choice? in
            guard let font = manager.font(withFamily: family, traits: [], weight: 5, size: 16),
                  font.coveredCharacterSet.contains("中"), font.coveredCharacterSet.contains("文") else { return nil }
            return Choice(name: family, label: manager.localizedName(forFamily: family, face: nil))
        }.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }()

    // Same writing systems as Scratch's editorFonts.ts. Keep Latin, numbers and emoji in the base font.
    private static let han = try! NSRegularExpression(pattern:
        #"[\x{3000}-\x{303F}\x{3100}-\x{312F}\x{31A0}-\x{31BF}\x{3400}-\x{4DBF}\x{4E00}-\x{9FFF}\x{F900}-\x{FAFF}\x{FF01}-\x{FF60}\x{FFE0}-\x{FFE6}\x{20000}-\x{2FA1F}\x{30000}-\x{3FFFF}]+"#)

    static func base(_ style: ReadingStyle, size: CGFloat, heading: Bool) -> NSFont {
        let weights: [Int: NSFont.Weight] = [500: .medium, 600: .semibold, 700: .bold, 800: .heavy]
        let weight: NSFont.Weight = heading ? weights[style.weight] ?? .semibold : .regular
        let system = NSFont.systemFont(ofSize: size, weight: weight)
        switch style.family {
        case .sans: return system
        case .serif:
            guard let descriptor = system.fontDescriptor.withDesign(.serif) else { return system }
            return NSFont(descriptor: descriptor, size: size) ?? system
        case .monospace: return NSFont.monospacedSystemFont(ofSize: size, weight: weight)
        }
    }

    static func applyChinese(to storage: NSMutableAttributedString, range: NSRange, style: ReadingStyle,
                             size: CGFloat, heading: Bool) {
        guard !style.chinese.isEmpty, range.length > 0,
              chineseFamilies.contains(where: { $0.name == style.chinese }) else { return }
        let weight = heading ? [500: 6, 600: 8, 700: 9, 800: 11][style.weight] ?? 8 : 5
        guard let font = NSFontManager.shared.font(withFamily: style.chinese, traits: [], weight: weight,
                                                   size: size) else { return }
        han.enumerateMatches(in: storage.string, range: range) { match, _, _ in
            if let match { storage.addAttribute(.font, value: font, range: match.range) }
        }
    }

    static func paragraph(_ style: ReadingStyle, heading: Bool = false) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        switch style.direction {
        case .auto: paragraph.baseWritingDirection = .natural
        case .ltr: paragraph.baseWritingDirection = .leftToRight
        case .rtl: paragraph.baseWritingDirection = .rightToLeft
        }
        if !heading {
            let height = style.pointSize * style.lineHeight
            paragraph.minimumLineHeight = height
            // Without an upper bound AppKit collapses the tightest options to the same leading.
            paragraph.maximumLineHeight = height
            paragraph.paragraphSpacing = style.pointSize * 0.19
        } else {
            paragraph.paragraphSpacing = style.pointSize * 0.375
        }
        return paragraph
    }
}
