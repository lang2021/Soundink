import SwiftUI
import WebKit

struct TypographyWeb: NSViewRepresentable {
    var resource = Bundle.main.url(forResource: "Sidebar", withExtension: "html")
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    let dark: Bool
    let editor: JournalEditor
    @ObservedObject var find: PageSearch
    let entry: String
    let fallback: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let web = context.coordinator.makeView(resource: resource, name: "typography", label: "Markdown 格式")
        find.formatBar = web
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.render()
    }

    static func dismantleNSView(_ web: WKWebView, coordinator: Coordinator) { coordinator.detach(web) }

    @MainActor final class Coordinator: LocalWebBridge {
        struct Payload: Encodable {
            let language: InterfaceLanguage
            let dark: Bool
            let active: [String]
            let entry: String
        }

        var parent: TypographyWeb
        private var last: Payload?
        init(_ parent: TypographyWeb) {
            self.parent = parent
            super.init()
            NotificationCenter.default.addObserver(self, selector: #selector(selectionChanged(_:)),
                                                    name: NSTextView.didChangeSelectionNotification, object: nil)
        }

        @objc private func selectionChanged(_ note: Notification) {
            if note.object as? NSTextView === parent.find.textView { render() }
        }

        override func render() {
            guard ready, let web else { return }
            let active = parent.find.rich != nil ? parent.find.richActive : parent.find.textView.map { MarkdownAction.active(in: $0.string, selection: $0.selectedRange()) } ?? []
            let state = Payload(language: parent.ui, dark: parent.dark, active: active, entry: parent.entry)
            guard last?.language != state.language || last?.dark != state.dark ||
                  last?.active != active || last?.entry != state.entry else { return }
            last = state
            web.underPageBackgroundColor = NSColor(Ink(dark: state.dark).paper)
            do {
                let data = try JSONEncoder().encode(state)
                let payload = try JSONSerialization.jsonObject(with: data)
                web.callAsyncJavaScript("window.renderTypography(state)", arguments: ["state": payload],
                                        in: nil, in: .page) { [weak self] result in
                    if case .failure = result { self?.fail() }
                }
            } catch { fail() }
        }

        override func receive(_ body: [String: Any]) {
            switch body["action"] as? String {
            case "format":
                let editor = parent.editor
                guard body["entry"] as? String == parent.entry,
                      editor.document?.entry.id == parent.entry,
                      let key = body["key"] as? String, let command = MarkdownAction(rawValue: key) else { return }
                if let rich = parent.find.rich {
                    rich.format(command, rows: body["rows"] as? Int ?? 3, cols: body["cols"] as? Int ?? 3)
                    return
                }
                guard let text = parent.find.textView else { return }
                command.apply(to: text, editor: editor,
                              rows: body["rows"] as? Int ?? 3, cols: body["cols"] as? Int ?? 3)
                render()
            default: break
            }
        }

        override func fallback() { parent.fallback() }
    }
}
