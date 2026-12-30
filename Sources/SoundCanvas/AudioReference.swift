import Foundation

/// Each standalone audio embed owns a card. Keep source ranges
/// so a normal edit can put the original spelling and whitespace back verbatim.
struct AudioReference {
    static let recording = "![录音](./audio.wav)"
    private static let extensions = ["wav", "m4a", "mp3", "aac", "aiff", "aif", "caf"]
    let block: Range<String.Index>
    private let destination: Range<String.Index>
    private let path: String

    init?(_ markdown: String) {
        guard let first = Self.all(in: markdown).first else { return nil }
        self = first
    }

    private init(block: Range<String.Index>, destination: Range<String.Index>, path: String) {
        self.block = block
        self.destination = destination
        self.path = path
    }

    static func all(in markdown: String) -> [AudioReference] {
        embeds(in: markdown, extensions: extensions)
    }

    static let imageExtensions = ["jpg","jpeg","png","gif","webp","heic","tiff","avif"]
    private static func embeds(in markdown: String, extensions: [String]) -> [AudioReference] {
        guard markdown.contains("![") else { return [] }
        var result: [AudioReference] = []
        var fence: Substring?
        var tail = markdown[...]
        while !tail.isEmpty {
            let start = tail.startIndex
            let line = tail.prefix { !$0.isNewline }
            tail = tail.dropFirst(line.count).dropFirst()
            let content = line.drop(while: { $0 == " " })
            guard line.distance(from: start, to: content.startIndex) <= 3 else { continue }
            if let open = fence {
                if content.hasPrefix(open), content.dropFirst(open.count).allSatisfy({ $0 == open.first || $0.isWhitespace }) {
                    fence = nil
                }
                continue
            }
            if content.hasPrefix("```") || content.hasPrefix("~~~") {
                fence = content.prefix { $0 == content.first }
                continue
            }
            guard content.hasPrefix("!["), let divider = content.firstIndex(of: "]"),
                  content[divider...].hasPrefix("]("), let end = content.lastIndex(of: ")"), end > divider,
                  content[content.index(after: end)...].allSatisfy(\.isWhitespace) else { continue }
            var target = content[content.index(divider, offsetBy: 2)..<end]
            if extensions.contains("png"), let title = target.range(of: #"\s+"[^"]*"$"#, options: .regularExpression) {
                target = target[..<title.lowerBound]
            }
            if target.hasPrefix("<"), target.hasSuffix(">") { target = target.dropFirst().dropLast() }
            guard !target.contains("]("), let decoded = target.removingPercentEncoding,
                  !decoded.contains("\0"), extensions.contains((decoded as NSString).pathExtension.lowercased()) else { continue }
            result.append(Self(block: start..<tail.drop(while: \.isNewline).startIndex,
                               destination: target.startIndex..<target.endIndex, path: String(target)))
        }
        return result
    }

    static func stripped(_ text: String) -> String {
        removing(all(in: text), from: text)
    }

    static func removing(_ links: [AudioReference], from text: String) -> String {
        guard !links.isEmpty else { return text }
        var result = ""
        var cursor = text.startIndex
        for link in links {
            result += text[cursor..<link.block.lowerBound]
            cursor = link.block.upperBound
        }
        return result + text[cursor...]
    }

    private func target(from file: URL) -> URL? {
        let file = GitHistory.origin(file)
        if path.lowercased().hasPrefix("file:///") {
            guard let url = URL(string: path), url.isFileURL, url.host().map({ $0.isEmpty }) ?? true else { return nil }
            return url
        }
        guard let decoded = path.removingPercentEncoding, !decoded.hasPrefix("//"),
              !decoded.prefix(while: { $0 != "/" }).contains(":") else { return nil }
        return URL(fileURLWithPath: decoded, isDirectory: false, relativeTo: file.deletingLastPathComponent()).absoluteURL
    }

    static func localFile(_ url: URL, in root: URL) -> URL? {
        let file = url.resolvingSymlinksInPath().standardizedFileURL
        let folder = root.resolvingSymlinksInPath().standardizedFileURL
        guard file.pathComponents.starts(with: folder.pathComponents),
              (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
        return file
    }

    func resolve(from file: URL, in root: URL) -> URL? {
        guard let url = target(from: file) else { return nil }
        return Self.localFile(url, in: root)
    }

    // History files are real Markdown documents in a different directory.
    static func relocated(_ text: String, from source: URL, to file: URL,
                          movingBundle: URL? = nil, includePictures: Bool = true) -> String {
        let source = GitHistory.origin(source).standardizedFileURL.resolvingSymlinksInPath()
        let file = GitHistory.origin(file).standardizedFileURL.resolvingSymlinksInPath()
        let folder = file.deletingLastPathComponent().standardizedFileURL
        guard source.deletingLastPathComponent().standardizedFileURL.path != folder.path else { return text }
        var result = ""
        var cursor = text.startIndex
        for link in embeds(in: text, extensions: extensions + imageExtensions) {
            let image = !extensions.contains(((link.path.removingPercentEncoding ?? link.path) as NSString).pathExtension.lowercased())
            if image && (!includePictures || link.path.hasPrefix("/") || link.path.contains("://")) { continue }
            guard let url = link.target(from: source) else { continue }
            let absolute = link.path.hasPrefix("/") || link.path.contains("://")
            let parts = url.standardizedFileURL.pathComponents
            let replacement: String
            if let movingBundle, parts.starts(with: movingBundle.pathComponents) {
                // Internal relative links travel with the bundle. Convert absolute ones to relative.
                guard absolute else { continue }
                replacement = link.movedPath(from: source, to: source.deletingLastPathComponent(), target: url)
            } else {
                guard !absolute else { continue }
                replacement = link.movedPath(from: source, to: folder, target: url)
            }
            result += text[cursor..<link.destination.lowerBound]
            result += replacement
            cursor = link.destination.upperBound
        }
        return result + text[cursor...]
    }

    // Exported notes need their own local assets outside the library boundary.
    static func copyPictures(_ markdown: String, from source: URL, to directory: URL) throws -> String {
        let source = GitHistory.origin(source)
        let root = Entry.root.standardizedFileURL
        let boundary = source.standardizedFileURL.pathComponents.starts(with: root.pathComponents)
            ? root : source.deletingLastPathComponent()
        var output = ""
        var cursor = markdown.startIndex
        var copied: [URL: String] = [:]
        for link in embeds(in: markdown, extensions: imageExtensions) {
            guard !link.path.contains("://"), !link.path.hasPrefix("/"),
                  let target = link.target(from: source),
                  let local = localFile(target, in: boundary) else { continue }
            if copied[local] == nil {
                if copied.isEmpty {
                    try Entry.files.createDirectory(at: directory, withIntermediateDirectories: false)
                }
                let name = UUID().uuidString + "." + local.pathExtension
                try Entry.files.copyItem(at: local, to: directory.appending(path: name))
                copied[local] = directory.lastPathComponent + "/" + name
            }
            output += markdown[cursor..<link.destination.lowerBound] + copied[local]!
            cursor = link.destination.upperBound
        }
        return output + markdown[cursor...]
    }

    private func movedPath(from source: URL, to folder: URL, target url: URL) -> String {
        // Loose notes keep exact Markdown spelling across a backup and restore.
        let origin = source.deletingLastPathComponent().standardizedFileURL
        if folder.deletingLastPathComponent().lastPathComponent == ".soundcanvas-history",
           folder.deletingLastPathComponent().deletingLastPathComponent().path == origin.path {
            return "../../" + path
        }
        if origin.deletingLastPathComponent().lastPathComponent == ".soundcanvas-history",
           origin.deletingLastPathComponent().deletingLastPathComponent().path == folder.path,
           path.hasPrefix("../../") {
            return String(path.dropFirst(6))
        }
        let isPicture = Self.imageExtensions.contains(((path.removingPercentEncoding ?? path) as NSString).pathExtension.lowercased())
        if isPicture, origin.deletingLastPathComponent().lastPathComponent == ".soundcanvas-history",
           folder.deletingLastPathComponent().lastPathComponent == ".soundcanvas-history",
           path.hasPrefix("../../") {
            let oldParent = origin.deletingLastPathComponent().deletingLastPathComponent()
            let newParent = folder.deletingLastPathComponent().deletingLastPathComponent()
            if newParent.pathComponents.starts(with: oldParent.pathComponents) {
                return String(repeating: "../", count: newParent.pathComponents.count - oldParent.pathComponents.count) + path
            }
        }
        if isPicture, folder.pathComponents.starts(with: origin.pathComponents),
           !path.hasPrefix("/"), !path.contains("://") {
            return String(repeating: "../", count: folder.pathComponents.count - origin.pathComponents.count) + path
        }
        let base = folder.pathComponents
        let parts = url.standardizedFileURL.pathComponents
        let shared = zip(base, parts).prefix { $0 == $1 }.count
        let path = (Array(repeating: "..", count: base.count - shared) + parts.dropFirst(shared)).joined(separator: "/")
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "%()#?"))
        return path.addingPercentEncoding(withAllowedCharacters: allowed) ?? self.path
    }
}
