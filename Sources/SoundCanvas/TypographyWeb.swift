import SwiftUI
import WebKit

struct TypographyWeb: NSViewRepresentable {
    var resource = Bundle.main.url(forResource: "Sidebar", withExtension: "html")
    @ObservedObject var preferences: ReadingPreferences
    let dark: Bool
    var editor: JournalEditor?
    var find: PageSearch?
    var entry = ""
    let fallback: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        context.coordinator.makeView(resource: resource, name: "typography", label: editor == nil ? "正文排版" : "Markdown 格式")
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.render()
    }

    static func dismantleNSView(_ web: WKWebView, coordinator: Coordinator) { coordinator.detach(web) }

    @MainActor final class Coordinator: LocalWebBridge {
        struct Payload: Encodable {
            let settings: ReadingStyle
            let dark: Bool
            let fonts: [JournalFonts.Choice]
            let active: [String]
            let editable: Bool
            let entry: String
        }

        var parent: TypographyWeb
        private var last: Payload?
        init(_ parent: TypographyWeb) {
            self.parent = parent
            super.init()
            guard parent.editor != nil else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(selectionChanged(_:)),
                                                    name: NSTextView.didChangeSelectionNotification, object: nil)
        }

        @objc private func selectionChanged(_ note: Notification) {
            if note.object as? NSTextView === parent.find?.textView { render() }
        }

        override func render() {
            guard ready, let web else { return }
            let settings = parent.preferences.style
            let editable = parent.editor != nil
            let active = parent.find?.textView.map { MarkdownAction.active(in: $0.string, selection: $0.selectedRange()) } ?? []
            guard last?.settings != settings || last?.dark != parent.dark || last?.active != active ||
                    last?.editable != editable || last?.entry != parent.entry else { return }
            let state = Payload(settings: settings, dark: parent.dark, fonts: editable ? [] : JournalFonts.chineseFamilies,
                                active: active, editable: editable, entry: parent.entry)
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
            let preferences = parent.preferences
            switch body["action"] as? String {
            case "format":
                guard let editor = parent.editor, body["entry"] as? String == parent.entry,
                      editor.document?.entry.id == parent.entry,
                      let key = body["key"] as? String, let command = MarkdownAction(rawValue: key),
                      let text = parent.find?.textView else { return }
                command.apply(to: text, editor: editor,
                              rows: body["rows"] as? Int ?? 3, cols: body["cols"] as? Int ?? 3)
                render()
            case "reset" where parent.editor == nil: preferences.reset()
            case "set" where parent.editor == nil:
                guard let key = body["key"] as? String else { return }
                preferences.change { style in
                    if let value = body["value"] as? String {
                        switch key {
                        case "family": style.family = ReadingStyle.Family(rawValue: value) ?? style.family
                        case "direction": style.direction = ReadingStyle.Direction(rawValue: value) ?? style.direction
                        case "width": style.width = ReadingStyle.Width(rawValue: value) ?? style.width
                        case "chinese":
                            if value.isEmpty || JournalFonts.chineseFamilies.contains(where: { $0.name == value }) {
                                style.chinese = value
                            }
                        default: break
                        }
                    } else if let number = body["value"] as? Double, number.isFinite, (0...4000).contains(number) {
                        switch key {
                        case "size": style.size = Int(number.rounded())
                        case "weight": style.weight = Int(number.rounded())
                        case "lineHeight": style.lineHeight = number
                        case "customWidth": style.customWidth = Int(number.rounded())
                        case "zoom": style.zoom = Int(number.rounded())
                        default: break
                        }
                    }
                }
            default: break
            }
        }

        override func fallback() { parent.fallback() }
    }
}
