import Foundation

/// The first standalone audio embed owns the pinned player. Keep source ranges
/// so a normal edit can put the original spelling and whitespace back verbatim.
struct AudioReference {
    static let recording = "![录音](./audio.wav)"
    private static let extensions = ["wav", "m4a", "mp3", "aac", "aiff", "aif", "caf"]
    let block: Range<String.Index>
    private let destination: Range<String.Index>
    private let path: String

    init?(_ markdown: String) {
        guard markdown.contains("![") else { return nil }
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
            if target.hasPrefix("<"), target.hasSuffix(">") { target = target.dropFirst().dropLast() }
            guard !target.contains("]("), let decoded = target.removingPercentEncoding,
                  !decoded.contains("\0"), Self.extensions.contains((decoded as NSString).pathExtension.lowercased()) else { continue }
            path = String(target)
            destination = target.startIndex..<target.endIndex
            block = start..<tail.drop(while: \.isNewline).startIndex
            return
        }
        return nil
    }

    private func target(from file: URL) -> URL? {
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
    static func relocated(_ text: String, from source: URL, to file: URL) -> String {
        let folder = file.deletingLastPathComponent().standardizedFileURL
        guard source.deletingLastPathComponent().standardizedFileURL.path != folder.path,
              let link = AudioReference(text), !link.path.hasPrefix("/"), !link.path.contains("://"),
              let url = link.target(from: source) else { return text }
        // Loose notes keep exact Markdown spelling across a backup and restore.
        let origin = source.deletingLastPathComponent().standardizedFileURL
        if folder.deletingLastPathComponent().lastPathComponent == ".soundcanvas-history",
           folder.deletingLastPathComponent().deletingLastPathComponent().path == origin.path {
            return text.replacingCharacters(in: link.destination, with: "../../" + link.path)
        }
        if origin.deletingLastPathComponent().lastPathComponent == ".soundcanvas-history",
           origin.deletingLastPathComponent().deletingLastPathComponent().path == folder.path,
           link.path.hasPrefix("../../") {
            return text.replacingCharacters(in: link.destination, with: String(link.path.dropFirst(6)))
        }
        let base = folder.pathComponents
        let parts = url.standardizedFileURL.pathComponents
        let shared = zip(base, parts).prefix { $0 == $1 }.count
        let path = (Array(repeating: "..", count: base.count - shared) + parts.dropFirst(shared)).joined(separator: "/")
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "%()#?"))
        guard let encoded = path.addingPercentEncoding(withAllowedCharacters: allowed) else { return text }
        return text.replacingCharacters(in: link.destination, with: encoded)
    }

    func removing(from source: String) -> String {
        String(source[..<block.lowerBound]) + source[block.upperBound...]
    }
}
