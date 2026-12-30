import AppKit
import WebKit
import UniformTypeIdentifiers

struct PreviewError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

final class TrialStore {
    let root: URL
    let fm = FileManager.default
    init(_ root: URL) throws {
        self.root = root.resolvingSymlinksInPath().standardizedFileURL
        guard (try? String(contentsOf: self.root.appendingPathComponent(".scratch-preview-root"), encoding: .utf8)) == "soundink-scratch-preview-v1" else {
            throw PreviewError("必须使用独立试验目录")
        }
    }
    func scoped(_ path: String) throws -> URL {
        let url = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL
        guard url.path.hasPrefix(root.path + "/") else { throw PreviewError("预览只能访问试验副本目录") }
        return url
    }
    func list() throws -> [[String: String]] {
        let file = root.appendingPathComponent("manifest.json")
        guard fm.fileExists(atPath: file.path) else { return [] }
        return try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: String]] ?? []
    }
    func note(_ path: String) throws -> URL {
        let url = try scoped(path)
        guard url.pathExtension.lowercased() == "md", try list().contains(where: { $0["path"] == url.path }) else {
            throw PreviewError("不是已导入的笔记副本")
        }
        return url
    }
    func read(_ path: String) throws -> [String: Any] {
        let url = try note(path)
        return ["path": url.path, "title": url.deletingPathExtension().lastPathComponent,
                "content": try String(contentsOf: url, encoding: .utf8),
                "modified": (try fm.attributesOfItem(atPath: url.path)[.modificationDate] as? Date ?? Date()).timeIntervalSince1970]
    }
    func save(_ path: String, _ text: String) throws {
        try text.write(to: note(path), atomically: true, encoding: .utf8)
    }
    func json(_ name: String, fallback: Any) throws -> Any {
        let url = root.appendingPathComponent(name)
        return fm.fileExists(atPath: url.path) ? try JSONSerialization.jsonObject(with: Data(contentsOf: url)) : fallback
    }
    func writeJSON(_ name: String, _ value: Any) throws {
        try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]).write(to: root.appendingPathComponent(name), options: .atomic)
    }
}

@MainActor
final class PreviewHost: NSObject, NSApplicationDelegate, WKScriptMessageHandlerWithReply, WKURLSchemeHandler, WKNavigationDelegate {
    let store: TrialStore
    var window: NSWindow!
    var web: WKWebView!
    var current: URL?
    var picked: Set<String> = []
    var selectedMenu: String?
    let testMode: Bool
    init(root: URL, testMode: Bool) throws { store = try TrialStore(root); self.testMode = testMode }
    func applicationDidFinishLaunching(_ notification: Notification) {
        let config = WKWebViewConfiguration()
        config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "preview")
        config.setURLSchemeHandler(self, forURLScheme: "trial")
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 820), styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
        window.title = "Soundink · Scratch 原版正文预览（只编辑副本）"
        window.contentView = web
        window.center()
        installMenu()
        if !testMode { window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
        web.load(URLRequest(url: URL(string: "trial://app/index.html")!))
        if testMode { Task { await self.runTests() } }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !testMode, web != nil else { return .terminateNow }
        Task {
            do {
                _ = try await web.callAsyncJavaScript("await window.previewFlush?.()", arguments: [:], in: nil, contentWorld: .page)
                NSApp.reply(toApplicationShouldTerminate: true)
            } catch {
                let alert = NSAlert(); alert.messageText = "副本保存未完成"; alert.informativeText = error.localizedDescription
                alert.addButton(withTitle: "取消退出"); alert.addButton(withTitle: "放弃本次修改并退出")
                NSApp.reply(toApplicationShouldTerminate: alert.runModal() == .alertSecondButtonReturn)
            }
        }
        return .terminateLater
    }
    func installMenu() {
        let menu = NSMenu()
        let appItem = NSMenuItem(); menu.addItem(appItem)
        let appMenu = NSMenu(); appItem.submenu = appMenu
        appMenu.addItem(withTitle: "退出 Scratch 预览", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: ""); menu.addItem(editItem)
        let edit = NSMenu(title: "Edit"); editItem.submenu = edit
        for (title, action, key) in [("Undo","undo:","z"),("Redo","redo:","Z"),("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        NSApp.mainMenu = menu
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(navigationAction.request.url?.scheme == "trial" ? .allow : .cancel)
    }
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        do {
            guard let url = task.request.url else { throw PreviewError("Missing URL") }
            let file: URL
            if url.host == "asset" {
                guard let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "path" })?.value else { throw PreviewError("Missing asset") }
                file = try store.scoped(path)
            } else {
                let resourceRoot = Bundle.main.resourceURL!.appendingPathComponent("Web").resolvingSymlinksInPath()
                let resource = resourceRoot.appendingPathComponent(url.path).standardizedFileURL.resolvingSymlinksInPath()
                if resource.path.hasPrefix(resourceRoot.path + "/"), store.fm.fileExists(atPath: resource.path) {
                    file = resource
                } else if let current {
                    file = try store.scoped(current.deletingLastPathComponent().appendingPathComponent(url.path).path)
                } else { throw PreviewError("Resource unavailable") }
            }
            let data = try Data(contentsOf: file)
            let ext = file.pathExtension.lowercased()
            let mime = ["html":"text/html","js":"application/javascript","css":"text/css","svg":"image/svg+xml","json":"application/json"][ext] ?? UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type":mime,"Access-Control-Allow-Origin":"*"])!
            task.didReceive(response); task.didReceive(data); task.didFinish()
        } catch { task.didFailWithError(error) }
    }
    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
    @objc func menuSelected(_ item: NSMenuItem) { selectedMenu = item.representedObject as? String }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        do {
            guard let body = message.body as? [String: Any], let command = body["command"] as? String else { throw PreviewError("Invalid command") }
            let args = body["args"] as? [String: Any] ?? [:]
            let result = try invoke(command, args)
            replyHandler(result, nil)
        } catch { replyHandler(nil, error.localizedDescription) }
    }
    func invoke(_ command: String, _ args: [String: Any]) throws -> Any {
        func string(_ key: String) throws -> String { guard let value = args[key] as? String else { throw PreviewError("Missing " + key) }; return value }
        switch command {
        case "preview_list": return try store.list()
        case "preview_read":
            let path = try string("path"); let value = try store.read(path); current = try store.note(path); return value
        case "preview_save": try store.save(try string("path"), try string("content")); return NSNull()
        case "save_file_direct":
            let url = try store.scoped(try string("path"))
            guard url == store.root.appendingPathComponent("export.md") else { throw PreviewError("只允许导出到试验目录") }
            try string("content").write(to: url, atomically: true, encoding: .utf8); return NSNull()
        case "get_settings": return try store.json("settings.json", fallback: ["theme":["mode":"system"]])
        case "update_settings":
            guard let value = args["newSettings"] as? [String:Any] else { throw PreviewError("Invalid settings") }
            try store.writeJSON("settings.json", value); return NSNull()
        case "get_notes_folder": return store.root.path
        case "list_local_font_families": return NSFontManager.shared.availableFontFamilies.sorted()
        case "get_local_font_faces":
            let members = NSFontManager.shared.availableMembers(ofFontFamily: try string("family")) ?? []
            let regular = members.min { abs(($0[2] as? Int ?? 5)-5) < abs(($1[2] as? Int ?? 5)-5) }?.first as? String
            let bold = members.first { ($0[2] as? Int ?? 0) >= 7 }?.first as? String
            return regular.map { ["regular":$0,"bold":bold as Any? ?? NSNull()] as [String:Any] } ?? NSNull()
        case "copy_to_clipboard":
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.setString(try string("text"), forType: .string) else { throw PreviewError("Copy failed") }
            return NSNull()
        case "open_url":
            guard let url = URL(string: try string("url")), ["https","http","mailto"].contains(url.scheme?.lowercased() ?? "") else { throw PreviewError("Unsupported URL") }
            NSWorkspace.shared.open(url); return NSNull()
        case "dialog_open":
            let panel = NSOpenPanel(); panel.allowedContentTypes = [.image]; panel.allowsMultipleSelection = false
            if panel.runModal() == .OK, let url = panel.url { picked.insert(url.path); return url.path }
            return NSNull()
        case "copy_image_to_assets":
            let source = try string("sourcePath")
            guard picked.remove(source) != nil else { throw PreviewError("请通过文件选择器选择图片") }
            return try image(Data(contentsOf: URL(fileURLWithPath: source)), ext: URL(fileURLWithPath: source).pathExtension)
        case "save_clipboard_image":
            guard let data = Data(base64Encoded: try string("base64Data")), data.count <= 32_000_000 else { throw PreviewError("Invalid image") }
            return try image(data, ext: "png")
        case "dialog_save": return store.root.appendingPathComponent("export.md").path
        case "preview_import": return try importNote()
        case "menu":
            let menu = NSMenu()
            for entry in args["items"] as? [[String:Any]] ?? [] {
                if entry["separator"] as? Bool == true { menu.addItem(.separator()); continue }
                let item = NSMenuItem(title: entry["text"] as? String ?? "", action: #selector(menuSelected(_:)), keyEquivalent: "")
                item.target = self; item.representedObject = entry["id"]; item.isEnabled = entry["enabled"] as? Bool ?? true; menu.addItem(item)
            }
            menu.autoenablesItems = false; selectedMenu = nil
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
            return selectedMenu as Any? ?? NSNull()
        default: throw PreviewError("预览尚未接入宿主操作：" + command)
        }
    }
    func image(_ data: Data, ext: String) throws -> String {
        guard NSImage(data: data) != nil else { throw PreviewError("Not an image") }
        let dir = store.root.appendingPathComponent("assets"); try store.fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let relative = "assets/" + UUID().uuidString + "." + ext
        try data.write(to: store.root.appendingPathComponent(relative), options: .atomic); return relative
    }
    func importNote() throws -> [[String:String]] {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.init(filenameExtension: "md")!]; panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let source = panel.url {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            process.arguments = [Bundle.main.resourceURL!.appendingPathComponent("prepare.py").path,
                                 "--root", store.root.path, "--note", source.path]
            let errors = Pipe(); process.standardError = errors
            process.standardOutput = Pipe()
            try process.run(); process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                throw PreviewError("导入副本失败：" + String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
            }
        }
        return try store.list()
    }

}

@main
struct PreviewMain {
    static func main() throws {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "--trial-root"), args.indices.contains(index+1) else { throw PreviewError("Missing --trial-root") }
        let host = try PreviewHost(root: URL(fileURLWithPath: args[index+1]), testMode: args.contains("--test"))
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.delegate = host
        withExtendedLifetime(host) { app.run() }
    }
}
