import SwiftUI
import WebKit
import PDFKit
import UniformTypeIdentifiers

/// The page owns the selection and undo stack. JournalEditor remains the only
/// source of drafts, revisions and disk writes, including for web edits.
struct HybridEditor: NSViewRepresentable {
    var resource = Bundle.main.url(forResource: "production", withExtension: "html", subdirectory: "ReferenceWeb")
    var referenceFocused = false
    @ObservedObject var editor: JournalEditor
    let find: PageSearch
    let entry: String
    let dark: Bool
    let reading: ReadingStyle
    let liveWidth: CGFloat?
    let leave: () -> Void
    let back: () -> Void
    let fallback: () -> Void
    var reclaim: (() -> Void)?
    var notes: [Entry] = []
    var select: (String) -> Void = { _ in }
    var report: (String) -> Void = { _ in }

    var addTerm: (String) -> Void = { _ in }
    static func shouldReclaim(after text: String) -> Bool {
        text.utf8.count > 128 * 1024 ||
            text.lazy.filter { $0 == "\n" }.prefix(600).count >= 600 ||
            text.range(of: "(?im)^\\s*([`]{3,}|~{3,})\\s*mermaid\\b", options: .regularExpression) != nil
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> WKWebView {
        let bridge = context.coordinator
        find.textView = nil
        find.rich = bridge
        let view = bridge.makeView(resource: resource, name: "manuscript", label: "Markdown")
        bridge.watchClicks()
        return view
    }
    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.render()
    }
    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.stop()
        coordinator.detach(view)
    }

    @MainActor final class Coordinator: LocalWebBridge {
        struct Appearance: Codable, Equatable {
            let reading: ReadingStyle
            let language: InterfaceLanguage
            let dark: Bool
            let width: CGFloat
            let focused: Bool
        }
        var parent: HybridEditor
        var usesReference: Bool { parent.resource?.lastPathComponent == "production.html" }
        private lazy var reference = ReferenceServices(owner: self)
        override func configure(_ config: WKWebViewConfiguration) {
            guard usesReference else { return }
            config.userContentController.addScriptMessageHandler(reference, contentWorld: .page, name: "reference")
            config.setURLSchemeHandler(reference, forURLScheme: "reference")
        }
        override func load(_ view: WKWebView, resource: URL) -> Bool {
            guard usesReference else { return false }
            reference.resources = resource.deletingLastPathComponent()
            view.load(URLRequest(url: URL(string: "reference://app/production.html")!))
            return true
        }
        override func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction,
                              decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if usesReference {
                let url = action.request.url
                decisionHandler(url?.scheme == "reference" && url?.host == "app" ? .allow : .cancel)
            } else { super.webView(view, decidePolicyFor: action, decisionHandler: decisionHandler) }
        }
        private var lastStyle: Appearance?
        private var blockedRepresentation = false
        private var lastText: String?
        private var loadedEntry: String?
        private var projectedTitle = false
        private var generation = 0
        private var reclaiming = false
        private var pendingFocus: (title: Bool, body: Bool)?
        private var editingTask: Task<Void, Never>?
        private var editingEpoch = 0
        private var monitor: Any?
        private var images: Task<Void, Never>?
        private var links: [String: String] = [:]
        private var suggestion: Task<Void, Never>?
        private(set) var composing = false
        init(_ parent: HybridEditor) { self.parent = parent }
        private var current: Bool {
            let editor = parent.editor
            return parent.find.rich === self && parent.entry == editor.document?.id &&
                !editor.raw && !editor.sourceMode
        }
        func watchClicks() {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                guard let self, current, parent.editor.editing, let window = web?.window,
                      event.window === window else { return event }
                let views = [web, parent.find.formatBar, parent.find.findBar].compactMap { $0 }
                if !views.contains(where: {
                    $0.window === window && $0.bounds.contains($0.convert(event.locationInWindow, from: nil))
                }) { parent.leave() }
                return event
            }
        }
        func stop() {
            editingEpoch += 1
            editingTask?.cancel()
            editingTask = nil
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            images?.cancel()
            suggestion?.cancel()
            if parent.find.rich === self { parent.find.rich = nil }
        }
        override func fallback() {
            guard current else { return }
            stop()
            parent.fallback()
        }
        private func send(_ action: String, _ values: [String: Any] = [:]) {
            guard current, ready, let web else { return }
            var command = values
            command["action"] = action
            command["generation"] = generation
            web.callAsyncJavaScript("window.manuscriptCommand(command)", arguments: ["command": command],
                                    in: nil, in: .page) { [weak self, generation] result in
                if case .failure = result, self?.generation == generation { self?.fail() }
            }
        }
        override func render() {
            guard ready, current, !reclaiming, let web, let doc = parent.editor.document,
                  let text = parent.editor.editing ? parent.editor.draft : parent.editor.displayedText else { return }
            if blockedRepresentation && parent.editor.representationError == nil && !parent.editor.editing {
                blockedRepresentation = false
                lastText = nil
            }
            let switching = loadedEntry != doc.id
            if switching, loadedEntry != nil, let reclaim = parent.reclaim,
               HybridEditor.shouldReclaim(after: lastText ?? "") {
                reclaiming = true
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.parent.find.rich === self else { return }
                    reclaim()
                }
                return
            }
            if switching || lastText != text {
                generation += 1
                if switching {
                    loadedEntry = doc.id
                    composing = false
                    suggestion?.cancel()
                    links.removeAll()
                    parent.find.visibleParagraph = ""
                }
                lastText = text
                // A recording's first sentence is a display heading. JournalPage
                // restores its original punctuation, timestamp and audio links.
                projectedTitle = parent.editor.page?.showsHeading == true && !text.isEmpty
                send("load", ["text": projectedTitle ? "# " + text : text,
                              "key": parent.find.visibleParagraph, "switching": switching, "path": doc.base.id.path])
                if !usesReference { loadImages(text, file: doc.base.id) }
                if usesReference && switching { loadReferenceNotes() }
                if parent.find.showing { search() }
            }
            let style = Appearance(reading: parent.reading, language: .current, dark: parent.dark,
                                   width: min(parent.liveWidth ?? parent.reading.maxWidth, 100_000), focused: parent.referenceFocused)
            if style != lastStyle {
                lastStyle = style
                web.underPageBackgroundColor = NSColor(Ink(dark: parent.dark).paper)
                guard let data = try? JSONEncoder().encode(style),
                      let state = try? JSONSerialization.jsonObject(with: data) else { fail(); return }
                send("style", ["style": state])
            }
            if let pendingFocus { focus(title: pendingFocus.title, body: pendingFocus.body) }
        }
        private func loadReferenceNotes() {
            let entries = parent.notes
            suggestion?.cancel()
            suggestion = Task { [weak self, generation] in
                let items = await Task.detached {
                    entries.map { ["title": JournalPreview($0).title, "id": $0.id] }
                }.value
                guard let self, !Task.isCancelled, self.generation == generation else { return }
                send("notes", ["items": items])
            }
        }
        private func loadImages(_ text: String, file: URL) {
            images?.cancel()
            guard text.contains("![") else { return }
            images = Task { [weak self, generation] in
                for line in text.split(whereSeparator: \.isNewline) {
                    guard !Task.isCancelled else { return }
                    let raw = line.trimmingCharacters(in: .whitespaces)
                    guard raw.hasPrefix("!["), let path = ManuscriptBlocks.picturePath(raw) else { continue }
                    let png = await Task.detached(priority: .utility) {
                        guard let cg = ManuscriptBlocks.decode(raw, file: file) else { return nil as String? }
                        return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?.base64EncodedString()
                    }.value
                    guard !Task.isCancelled, self?.generation == generation else { return }
                    if let png { self?.send("image", ["key": path, "text": png]) }
                }
            }
        }
        func copyHTML() { send("copyHTML") }

        func printDocument() {
            guard let web, let window = web.window else { return }
            Task { [weak self, generation] in
                do {
                    let info = NSPrintInfo.shared.copy() as! NSPrintInfo
                    let document = try await Self.printPDF(web, info: info)
                    guard let self, self.current, self.generation == generation,
                          let operation = document.printOperation(for: info, scalingMode: .pageScaleDownToFit,
                                                                  autoRotate: false) else { return }
                    operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
                } catch { self?.parent.report(error.localizedDescription) }
            }
        }

        static func printPDF(_ web: WKWebView, info: NSPrintInfo) async throws -> PDFDocument {
            let pages = try await web.evaluateJavaScript("window.referenceState?.().pages ?? null") as? [String: Any]
            guard let pages, let count = pages["count"] as? Int, let original = pages["index"] as? Int else {
                return try await printRenderedPDF(web, info: info)
            }
            func select(_ index: Int) async throws {
                _ = try await web.callAsyncJavaScript("window.referencePage(index)", arguments: ["index": index], in: nil, contentWorld: .page)
                for _ in 0..<100 {
                    let ready = try await web.callAsyncJavaScript("return window.referenceState().pages.index === index && !window.referenceState().loading", arguments: ["index": index], in: nil, contentWorld: .page) as? Bool
                    if ready == true {
                        _ = try await web.evaluateJavaScript("document.getElementById('root').scrollHeight")
                        return
                    }
                    try await Task.sleep(for: .milliseconds(20))
                }
                throw Failure("无法载入打印分段")
            }
            let result = PDFDocument()
            do {
                for index in 0..<count {
                    try await select(index)
                    let section = try await printRenderedPDF(web, info: info)
                    for page in 0..<section.pageCount {
                        if let value = section.page(at: page) { result.insert(value, at: result.pageCount) }
                    }
                }
                try await select(original)
            } catch { try? await select(original); throw error }
            return result
        }

        private static func printRenderedPDF(_ web: WKWebView, info: NSPrintInfo) async throws -> PDFDocument {
            let width = max(320, info.paperSize.width - info.leftMargin - info.rightMargin)
            let height = max(400, info.paperSize.height - info.topMargin - info.bottomMargin)
            let result = PDFDocument()
            let bounds = try await web.evaluateJavaScript("""
                (() => {
                  const root = document.getElementById('root');
                  root.classList.add('printing');
                  root.style.width = '\(width)px';
                  return root.scrollHeight;
                })()
                """)
            do {
                guard let total = bounds as? NSNumber else { throw Failure("无法读取文档尺寸") }
                var y: CGFloat = 0
                while y < total.doubleValue {
                    let config = WKPDFConfiguration()
                    config.rect = NSRect(x: 0, y: y, width: width, height: min(height, total.doubleValue - y))
                    let data = try await web.pdf(configuration: config)
                    guard let page = PDFDocument(data: data)?.page(at: 0) else { throw Failure("无法生成打印页") }
                    result.insert(page, at: result.pageCount)
                    y += height
                }
            } catch {
                _ = try? await web.evaluateJavaScript("document.getElementById('root').classList.remove('printing');document.getElementById('root').style.width=''")
                throw error
            }
            _ = try await web.evaluateJavaScript("document.getElementById('root').classList.remove('printing');document.getElementById('root').style.width=''")
            return result
        }

        func performEditingCommand(_ action: String) -> Bool {
            guard ["copy", "cut", "paste", "undo", "redo", "selectAll"].contains(action), current, ready, !composing, let web,
                  let responder = web.window?.firstResponder as? NSView,
                  responder === web || responder.isDescendant(of: web) else { return false }
            let previous = editingTask
            let generation = generation, epoch = editingEpoch
            editingTask = Task { [weak self, weak web] in
                await previous?.value
                guard let self, let web, !Task.isCancelled, current, self.generation == generation,
                      editingEpoch == epoch, !composing,
                      let responder = web.window?.firstResponder as? NSView,
                      responder === web || responder.isDescendant(of: web) else { return }
                do {
                    var command: [String: Any] = ["action": action, "generation": generation]
                    if action == "paste" {
                        let board = NSPasteboard.general
                        guard board.string(forType: .html) != nil || board.string(forType: .string) != nil else {
                            _ = web.tryToPerform(NSSelectorFromString("paste:"), with: nil)
                            return
                        }
                        command["html"] = board.string(forType: .html) ?? ""
                        command["text"] = board.string(forType: .string) ?? ""
                    }
                    let result = try await web.callAsyncJavaScript("return window.manuscriptEditingCommand(command)",
                        arguments: ["command": command], in: nil, contentWorld: .page) as? [String: Any] ?? [:]
                    guard current, self.generation == generation, editingEpoch == epoch, !Task.isCancelled else { return }
                    if result["native"] as? Bool == true {
                        _ = web.tryToPerform(NSSelectorFromString(action + ":"), with: nil)
                    } else if let text = result["text"] as? String, let html = result["html"] as? String {
                        let item = NSPasteboardItem()
                        item.setString(text, forType: .string)
                        if !html.isEmpty { item.setString(html, forType: .html) }
                        NSPasteboard.general.clearContents()
                        guard NSPasteboard.general.writeObjects([item]) else { throw Failure("无法写入剪贴板") }
                        if let ticket = result["ticket"] as? Int {
                            _ = try await web.callAsyncJavaScript("return window.manuscriptEditingCommand(command)",
                                arguments: ["command": ["action": "commitCut", "generation": generation, "ticket": ticket]],
                                in: nil, contentWorld: .page)
                        }
                    }
                } catch {
                    guard current, self.generation == generation, !Task.isCancelled else { return }
                    editingEpoch += 1
                    parent.report(error.localizedDescription)
                }
            }
            return true
        }

        func focus(title: Bool = false, body: Bool = false) {
            guard ready else { pendingFocus = (title, body); return }
            pendingFocus = nil
            web?.window?.makeFirstResponder(web)
            send("focus", ["all": title, "body": body])
        }
        func format(_ action: MarkdownAction, rows: Int = 3, cols: Int = 3) {
            guard !composing else { return }
            focus()
            send("format", ["key": action.rawValue, "rows": rows, "cols": cols])
        }
        func search(index: Int = 0) {
            send("find", ["text": parent.find.query, "index": index])
        }
        func replace(all: Bool) {
            guard !composing, parent.editor.editing else { return }
            send("replace", ["all": all, "key": parent.find.query, "text": parent.find.replacement])
        }
        private func insertPicture(_ input: Data) {
            guard current, loadedEntry == parent.entry, let file = parent.editor.document?.base.id else { return }
            let directory = file.deletingLastPathComponent()
            let name = UUID().uuidString + ".png"
            Task { [weak self, generation] in
                do {
                    let png = try await Task.detached {
                        guard let image = NSBitmapImageRep(data: input),
                              let data = image.representation(using: .png, properties: [:]) else {
                            throw Failure("无法读取图片")
                        }
                        return data
                    }.value
                    guard let self, self.current, self.generation == generation else { return }
                    try png.write(to: directory.appending(path: name), options: .withoutOverwriting)
                    send("insertImage", ["key": name])
                    send("image", ["key": name, "text": png.base64EncodedString()])
                } catch { self?.parent.report(error.localizedDescription) }
            }
        }

        override func receive(_ body: [String: Any]) {
            guard current, loadedEntry == parent.entry, body["generation"] as? Int == generation else { return }
            let editor = parent.editor, find = parent.find
            switch body["action"] as? String {
            case "safeState":
                if usesReference, editor.representationError != nil { blockedRepresentation = false; editor.representationError = nil; editor.saveError = nil }
            case "unsafeSave":
                blockedRepresentation = true
                editor.edit()
                editor.representationError = body["text"] as? String
                editor.saveError = editor.representationError
            case "addTerm":
                if let term = body["text"] as? String { parent.addTerm(term) }
            case "clipboardCommand":
                guard let command = body["key"] as? String, ["copy", "cut", "paste"].contains(command),
                      let web, web.window?.isKeyWindow == true else { return }
                web.window?.makeFirstResponder(web)
                if !performEditingCommand(command) { _ = web.tryToPerform(NSSelectorFromString(command + ":"), with: nil) }
            case "copy", "html":
                guard let value = body["text"] as? String else { return }
                let type: NSPasteboard.PasteboardType = body["action"] as? String == "html" ? .html : .string
                NSPasteboard.general.clearContents()
                let copied = NSPasteboard.general.setString(value, forType: type)
                if let button = body["copyButton"] as? String {
                    web?.callAsyncJavaScript("""
                        document.getElementById(button)?.dispatchEvent(new CustomEvent('code-copy-result',{detail:copied}));
                        """, arguments: ["button": button, "copied": copied], in: nil, in: .page) { _ in }
                }
            case "imagePaste":
                if let raw = body["text"] as? String, let bytes = Data(base64Encoded: raw) { insertPicture(bytes) }
            case "imagePicker":
                guard let window = web?.window else { return }
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.image]
                panel.beginSheetModal(for: window) { [weak self, generation] response in
                    guard response == .OK, let url = panel.url else { return }
                    Task { @MainActor in
                        do {
                            let data = try await Task.detached { try Data(contentsOf: url) }.value
                            if self?.generation == generation { self?.insertPicture(data) }
                        } catch { self?.parent.report(error.localizedDescription) }
                    }
                }
            case "suggest":
                let query = body["text"] as? String ?? ""
                let entries = parent.notes
                suggestion?.cancel()
                suggestion = Task { [weak self, generation] in
                    let matches = await Task.detached {
                        entries.compactMap { entry -> [String: String]? in
                            let title = JournalPreview(entry).title
                            guard query.isEmpty || title.localizedCaseInsensitiveContains(query) else { return nil }
                            return ["title": title, "id": entry.id, "folder": NoteDirectory.parent(of: entry)]
                        }
                    }.value
                    guard let self, !Task.isCancelled, self.generation == generation else { return }
                    var items = [[String: String]]()
                    for row in matches.prefix(10) {
                        guard let title = row["title"], let id = row["id"] else { continue }
                        let key = matches.filter { $0["title"] == title }.count > 1 ? id : title
                        links[key] = id
                        items.append(["key": key, "title": title, "folder": row["folder"] ?? ""])
                    }
                    send("suggest", ["text": query, "items": items])
                }
            case "jump":
                guard let key = body["key"] as? String else { return }
                let notes = parent.notes
                if let id = links[key], notes.contains(where: { $0.id == id }) { parent.select(id); return }
                Task { [weak self, generation] in
                    let matches = await Task.detached {
                        notes.filter { $0.id == key || JournalPreview($0).title == key }
                    }.value
                    guard let self, self.current, self.generation == generation else { return }
                    if matches.count == 1 { parent.select(matches[0].id) }
                    else { parent.report("找不到唯一的笔记 · " + key) }
                }
            case "open":
                if let value = body["key"] as? String, let url = URL(string: value),
                   ["https","http"].contains(url.scheme?.lowercased() ?? ""), url.host != nil {
                    NSWorkspace.shared.open(url)
                }
            case "visible":
                find.visibleParagraph = body["text"] as? String ?? ""
            case "composition": composing = body["active"] as? Bool == true
            case "focus": editor.edit()
            case "leave": web?.window?.makeFirstResponder(nil); parent.leave()
            case "escape":
                if find.showing { find.close() } else { parent.back() }
            case "change":
                if usesReference, editor.representationError != nil { blockedRepresentation = false; editor.representationError = nil; editor.saveError = nil }
                guard var text = body["text"] as? String else { return }
                if projectedTitle && text.hasPrefix("# ") { text.removeFirst(2) }
                if usesReference, projectedTitle, let page = editor.page { text = page.referenceDraft(text) }
                lastText = text
                editor.edit()
                editor.draft = text
            case "selection":
                let keys = body["active"] as? [String] ?? []
                if find.richActive != keys { find.richActive = keys }
            case "matches": find.receiveMatches(body)
            default: break
            }
        }
    }
}

/// Reset only at document boundaries so active edits and selections stay intact.
struct ManuscriptHost: View {
    var editor: HybridEditor
    @State private var generation = 0
    var body: some View {
        var page = editor
        page.reclaim = { generation += 1 }
        return page.id(generation)
    }
}
