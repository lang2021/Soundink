import AppKit
import WebKit
import UniformTypeIdentifiers

extension Notification.Name {
    static let referenceWidthChanged = Notification.Name("Soundink.referenceWidthChanged")
}

struct ReferenceWidthChange {
    let preset: ReadingStyle.Width
    let points: Int
}

/// Host capabilities for the pinned editor. Manuscript writes still pass through
/// HybridEditor generation checks and JournalEditor revisions, never a file RPC.
@MainActor final class ReferenceServices: NSObject, WKScriptMessageHandlerWithReply, WKURLSchemeHandler {
    weak var owner: HybridEditor.Coordinator?
    var resources: URL?
    private var picked: Set<String> = []
    private var exports: Set<String> = []
    private var selectedMenu: String?
    init(owner: HybridEditor.Coordinator) { self.owner = owner }
    private var file: URL? { owner?.parent.editor.document?.base.id }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        do {
            guard message.frameInfo.isMainFrame, message.webView === owner?.web,
                  let url = message.frameInfo.request.url, url.scheme == "reference", url.host == "app",
                  let body = message.body as? [String: Any], let command = body["command"] as? String else {
                throw Failure("Invalid editor request")
            }
            replyHandler(try invoke(command, body["args"] as? [String: Any] ?? [:]), nil)
        } catch { replyHandler(nil, error.localizedDescription) }
    }
    func invoke(_ command: String, _ args: [String: Any]) throws -> Any {
        func string(_ key: String) throws -> String {
            guard let value = args[key] as? String else { throw Failure("Missing " + key) }; return value
        }
        switch command {
        case "get_settings":
            let r = owner?.parent.reading ?? ReadingStyle()
            return ["theme": ["mode": owner?.parent.dark == true ? "dark" : "light"],
                    "editorFont": ["baseFontFamily": r.family.rawValue, "chineseFontFamily": r.chinese.isEmpty ? NSNull() : r.chinese as Any,
                                   "baseFontSize": r.size, "boldWeight": r.weight, "lineHeight": r.lineHeight],
                    "editorWidth": r.width.rawValue, "customEditorWidthPx": r.customWidth,
                    "interfaceZoom": Double(r.zoom) / 100, "textDirection": r.direction.rawValue] as [String: Any]
        case "update_settings":
            // The reference width handles are the only settings writer in this host.
            if let settings = args["newSettings"] as? [String: Any],
               let raw = settings["editorWidth"] as? String, let preset = ReadingStyle.Width(rawValue: raw) {
                let width = settings["customEditorWidthPx"] as? Int ?? 768
                guard (480...3840).contains(width) else { throw Failure("Invalid editor width") }
                NotificationCenter.default.post(name: .referenceWidthChanged,
                    object: ReferenceWidthChange(preset: preset, points: width))
            }
            return NSNull()
        case "get_notes_folder":
            guard let file else { throw Failure("No active note") }; return file.deletingLastPathComponent().path
        case "list_local_font_families": return NSFontManager.shared.availableFontFamilies.sorted()
        case "get_local_font_faces":
            let members = NSFontManager.shared.availableMembers(ofFontFamily: try string("family")) ?? []
            let regular = members.min { abs(($0[2] as? Int ?? 5)-5) < abs(($1[2] as? Int ?? 5)-5) }?.first as? String
            let bold = members.first { ($0[2] as? Int ?? 0) >= 7 }?.first as? String
            return regular.map { ["regular": $0, "bold": bold as Any? ?? NSNull()] as [String: Any] } ?? NSNull()
        case "copy_to_clipboard":
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.setString(try string("text"), forType: .string) else { throw Failure("Copy failed") }
            return NSNull()
        case "open_url":
            guard let url = URL(string: try string("url")), ["https", "http", "mailto"].contains(url.scheme?.lowercased() ?? "") else { throw Failure("Unsupported URL") }
            NSWorkspace.shared.open(url); return NSNull()
        case "dialog_open":
            let panel = NSOpenPanel(); panel.allowedContentTypes = [.image]
            if panel.runModal() == .OK, let url = panel.url { picked.insert(url.path); return url.path }; return NSNull()
        case "copy_image_to_assets":
            let path = try string("sourcePath")
            guard picked.remove(path) != nil else { throw Failure("Select the image first") }
            return try image(Data(contentsOf: URL(fileURLWithPath: path)))
        case "save_clipboard_image":
            guard let bytes = Data(base64Encoded: try string("base64Data")), bytes.count <= 32_000_000 else { throw Failure("Invalid image") }
            return try image(bytes)
        case "dialog_save":
            let panel = NSSavePanel(); panel.allowedContentTypes = [.text]; panel.nameFieldStringValue = "Note.md"
            if panel.runModal() == .OK, let url = panel.url { exports.insert(url.path); return url.path }; return NSNull()
        case "save_file_direct":
            let path = try string("path")
            guard exports.remove(path) != nil else { throw Failure("Choose an export destination first") }
            try string("content").write(toFile: path, atomically: true, encoding: .utf8); return NSNull()
        case "menu":
            let menu = NSMenu(); menu.autoenablesItems = false; selectedMenu = nil
            for row in args["items"] as? [[String: Any]] ?? [] {
                if row["separator"] as? Bool == true { menu.addItem(.separator()); continue }
                let item = NSMenuItem(title: row["text"] as? String ?? "", action: #selector(menuSelected(_:)), keyEquivalent: "")
                item.target = self; item.representedObject = row["id"]; item.isEnabled = row["enabled"] as? Bool ?? true; menu.addItem(item)
            }
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
            return selectedMenu as Any? ?? NSNull()
        default: throw Failure("Unsupported editor operation: " + command)
        }
    }
    @objc private func menuSelected(_ item: NSMenuItem) { selectedMenu = item.representedObject as? String }
    private func image(_ data: Data) throws -> String {
        guard let file, let image = NSBitmapImageRep(data: data), let png = image.representation(using: .png, properties: [:]) else { throw Failure("Invalid image") }
        let directory = file.deletingLastPathComponent().appending(path: "assets")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let relative = "assets/" + UUID().uuidString + ".png"
        try png.write(to: file.deletingLastPathComponent().appending(path: relative), options: .withoutOverwriting)
        return relative
    }
    func webView(_ view: WKWebView, start task: WKURLSchemeTask) {
        do {
            guard let url = task.request.url, let resources else { throw Failure("Invalid resource") }
            let target: URL
            if url.host == "app" {
                let root = resources.resolvingSymlinksInPath().standardizedFileURL
                target = root.appending(path: url.path).resolvingSymlinksInPath().standardizedFileURL
                guard target.path.hasPrefix(root.path + "/") else { throw Failure("Invalid resource path") }
            } else {
                guard url.host == "asset", let file,
                      let raw = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "path" })?.value else { throw Failure("Invalid attachment") }
                let base = file.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
                target = (raw.hasPrefix("/") ? URL(fileURLWithPath: raw) : base.appending(path: raw)).resolvingSymlinksInPath().standardizedFileURL
                let text = owner?.parent.editor.page?.original ?? ""
                guard target.path.hasPrefix(base.path + "/") || text.contains(raw),
                      ["png", "jpg", "jpeg", "gif", "webp", "svg", "heic", "tiff"].contains(target.pathExtension.lowercased()) else { throw Failure("Attachment outside note") }
            }
            let bytes = try Data(contentsOf: target)
            let mime: String
            switch target.pathExtension {
            case "js": mime = "text/javascript"
            case "css": mime = "text/css"
            case "html": mime = "text/html"
            default: mime = UTType(filenameExtension: target.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            }
            task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": mime, "Access-Control-Allow-Origin": "*"])!)
            task.didReceive(bytes); task.didFinish()
        } catch { task.didFailWithError(error) }
    }
    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
}
