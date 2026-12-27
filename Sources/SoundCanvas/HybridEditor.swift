import SwiftUI
import WebKit

/// The page owns the selection and undo stack. JournalEditor remains the only
/// source of drafts, revisions and disk writes, including for web edits.
struct HybridEditor: NSViewRepresentable {
    var resource = Bundle.main.url(forResource: "Sidebar", withExtension: "html")
    @ObservedObject var editor: JournalEditor
    let find: PageSearch
    let entry: String
    let dark: Bool
    let reading: ReadingStyle
    let liveWidth: CGFloat?
    let leave: () -> Void
    let back: () -> Void
    let fallback: () -> Void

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
            let dark: Bool
            let width: CGFloat
        }
        var parent: HybridEditor
        private var lastStyle: Appearance?
        private var lastText: String?
        private var projectedTitle = false
        private var generation = 0
        private var pendingFocus: Bool?
        private var monitor: Any?
        private var images: Task<Void, Never>?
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
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            images?.cancel()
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
            guard ready, current, let web, let doc = parent.editor.document,
                  let text = parent.editor.editing ? parent.editor.draft : parent.editor.displayedText else { return }
            if lastText != text {
                generation += 1
                lastText = text
                // A recording's first sentence is a display heading. JournalPage
                // restores its original punctuation, timestamp and audio links.
                projectedTitle = parent.editor.page?.showsHeading == true && !text.isEmpty
                send("load", ["text": projectedTitle ? "# " + text : text])
                loadImages(text, file: doc.base.id)
                if parent.find.showing { search() }
            }
            let style = Appearance(reading: parent.reading, dark: parent.dark,
                                   width: min(parent.liveWidth ?? parent.reading.maxWidth, 100_000))
            if style != lastStyle {
                lastStyle = style
                web.underPageBackgroundColor = NSColor(Ink(dark: parent.dark).paper)
                guard let data = try? JSONEncoder().encode(style),
                      let state = try? JSONSerialization.jsonObject(with: data) else { fail(); return }
                send("style", ["style": state])
            }
            if let pendingFocus { focus(title: pendingFocus) }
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
        func focus(title: Bool = false) {
            guard ready else { pendingFocus = title; return }
            pendingFocus = nil
            web?.window?.makeFirstResponder(web)
            send("focus", ["all": title])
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
        override func receive(_ body: [String: Any]) {
            guard current, body["generation"] as? Int == generation else { return }
            let editor = parent.editor, find = parent.find
            switch body["action"] as? String {
            case "composition": composing = body["active"] as? Bool == true
            case "focus": editor.edit()
            case "leave": web?.window?.makeFirstResponder(nil); parent.leave()
            case "escape":
                if find.showing { find.close() } else { parent.back() }
            case "change":
                guard var text = body["text"] as? String else { return }
                if projectedTitle && text.hasPrefix("# ") { text.removeFirst(2) }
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
