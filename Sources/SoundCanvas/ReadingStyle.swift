import AppKit

/// Presentation only. No setting is serialized into a diary or a revision.
struct ReadingStyle: Codable, Equatable {
    enum Family: String, Codable { case sans = "system-sans", serif, monospace }
    enum Direction: String, Codable { case auto, ltr, rtl }
    var family: Family = .sans
    var chinese = ""
    var size = 16
    var letterSpacing = 0.0
    var weight = 600
    var lineHeight = 1.6
    var direction: Direction = .auto
    enum Width: String, Codable { case narrow, normal, wide, full, custom }
    var width: Width = .normal
    var customWidth = 768
    var zoom = 100
    var maxWidth: CGFloat {
        switch width {
        case .narrow: 576
        case .normal: 768
        case .wide: 1024
        case .full: .infinity
        case .custom: CGFloat(customWidth)
        }
    }
    var pointSize: CGFloat { CGFloat(size) }
}

@MainActor
final class ReadingPreferences: ObservableObject {
    private let defaults: UserDefaults
    private static let key = "manuscriptFontSize"
    private static let spacingKey = "manuscriptLetterSpacing"
    private static let appearance = "readingAppearance"
    @Published private(set) var colors: [String: String]
    @Published private(set) var style: ReadingStyle {
        didSet {
            defaults.set(try? JSONEncoder().encode(style), forKey: Self.appearance)
            defaults.set(style.size, forKey: Self.key)
            defaults.set(style.letterSpacing, forKey: Self.spacingKey)
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        colors = defaults.dictionary(forKey: "paperColors") as? [String: String] ?? [:]
        if let data = defaults.data(forKey: Self.appearance),
           let saved = try? JSONDecoder().decode(ReadingStyle.self, from: data) {
            style = saved
            return
        }
        // Keep the old preferences intact for downgrades. Only import the visible setting.
        struct Previous: Decodable { let size: Int }
        let previous = defaults.data(forKey: "manuscriptTypography").flatMap {
            try? JSONDecoder().decode(Previous.self, from: $0)
        }
        let size = defaults.object(forKey: Self.key) as? Int ?? previous?.size ?? 16
        let spacing = defaults.double(forKey: Self.spacingKey)
        style = ReadingStyle(size: min(24, max(12, size)), letterSpacing: Self.normalizedSpacing(spacing))
    }

    func change(_ key: String, value: String) {
        var next = style
        switch key {
        case "family":
            guard let family = ReadingStyle.Family(rawValue: value) else { return }
            next.family = family
            if family == .monospace && next.weight == 500 { next.weight = 600 }
        case "chinese":
            guard value.isEmpty || JournalFonts.chineseFamilies.contains(where: { $0.name == value }) else { return }
            next.chinese = value
        case "weight":
            guard let n = Int(value), [500, 600, 700, 800].contains(n),
                  !(n == 500 && next.family == .monospace) else { return }
            next.weight = n
        case "lineHeight":
            guard let n = Double(value), (1...2.5).contains(n) else { return }
            next.lineHeight = (n * 10).rounded() / 10
        case "direction":
            guard let direction = ReadingStyle.Direction(rawValue: value) else { return }
            next.direction = direction
        case "width":
            guard let width = ReadingStyle.Width(rawValue: value) else { return }
            next.width = width
        case "customWidth":
            guard let n = Int(value), (480...3840).contains(n) else { return }
            next.customWidth = n
        case "zoom":
            guard let n = Int(value), (70...150).contains(n), n % 5 == 0 else { return }
            next.zoom = n
        case "reset": next = ReadingStyle()
        default: return
        }
        if next != style { style = next }
    }

    static let colorKeys = ["bg", "bg-secondary", "bg-muted", "bg-emphasis", "text", "text-muted", "accent", "border", "selection"]
    func color(mode: String, key: String, hex: String) {
        guard ["light", "dark"].contains(mode) else { return }
        if key == "reset" {
            colors = colors.filter { !$0.key.hasPrefix(mode + ":") }
        } else {
            guard Self.colorKeys.contains(key), hex.isEmpty || hex.range(of: "^#[a-fA-F0-9]{6}$", options: .regularExpression) != nil else { return }
            colors[mode + ":" + key] = hex.isEmpty ? nil : hex
        }
        defaults.set(colors, forKey: "paperColors")
        NotificationCenter.default.post(name: .paperColorsChanged, object: nil)
    }

    private static func normalizedSpacing(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return (min(4, max(-1, value)) * 2).rounded() / 2
    }

    func setLetterSpacing(_ value: Double) {
        let next = Self.normalizedSpacing(value)
        guard next != style.letterSpacing else { return }
        style.letterSpacing = next
    }

    func setSize(_ size: Int) {
        let next = min(24, max(12, size))
        guard next != style.size else { return }
        style.size = next
    }
}

@MainActor
enum JournalFonts {
    struct Choice: Encodable, Equatable {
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
