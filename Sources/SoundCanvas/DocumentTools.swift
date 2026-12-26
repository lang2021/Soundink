import SwiftUI
import WebKit

enum SaveStatus: String, Encodable {
    case saved, dirty, external, failed, unavailable

    @MainActor init(_ editor: JournalEditor, external: Bool) {
        if editor.saveError != nil { self = .failed }
        else if external { self = .external }
        else if editor.dirty { self = .dirty }
        else { self = .saved }
    }

    var indicator: (name: String, icon: String) {
        switch self {
        case .saved: ("所有更改已保存", "checkmark.circle")
        case .unavailable: ("稿件尚未生成", "circle")
        case .dirty: ("尚未保存，离开正文时自动保存", "circle.fill")
        case .external: ("磁盘上的稿件已更新", "arrow.clockwise")
        case .failed: ("保存失败，草稿已保留", "xmark.circle")
        }
    }
}

struct DocumentTools: View {
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    @ObservedObject var library: LibrarySearch
    let entry: String
    let dark: Bool
    let source: Bool
    let finding: Bool
    let status: SaveStatus
    let perform: (DiaryAction) -> Void
    @State private var failed = false

    var body: some View {
        let pinned = library.pinned.contains(entry)
        if failed {
            HStack(spacing: 1) {
                Image(systemName: status.indicator.icon).help(status.indicator.name)
                    .accessibilityLabel(status.indicator.name).frame(width: 28)
                ToolButton(pinned ? ui("取消置顶", "Unpin") : ui("置顶", "Pin"), pinned ? "pin.fill" : "pin") { perform(.pin) }
                ToolButton(ui("篇内查找 ⌘F", "Find in note ⌘F"), "magnifyingglass") { perform(.find) }
                ToolButton(source ? ui("返回排版视图 ⇧⌘M", "Show formatted text ⇧⌘M") : ui("查看 Markdown 源码 ⇧⌘M", "View Markdown source ⇧⌘M"),
                           source ? "text.alignleft" : "chevron.left.forwardslash.chevron.right") { perform(.source) }
                ToolButton(ui("导出 Markdown…", "Export Markdown…"), "square.and.arrow.up") { perform(.export) }
            }
        } else {
            DocumentToolsWeb(state: .init(entry: entry, dark: dark, pinned: pinned, source: source,
                                          finding: finding, status: status, language: ui),
                             perform: perform, fallback: { failed = true })
                .frame(width: 144, height: 28)
        }
    }
}

struct DocumentToolsWeb: NSViewRepresentable {
    struct Payload: Encodable, Equatable {
        let entry: String
        let dark, pinned, source, finding: Bool
        let status: SaveStatus
        var language: InterfaceLanguage = .zh
    }

    var resource = Bundle.main.url(forResource: "Sidebar", withExtension: "html")
    let state: Payload
    let perform: (DiaryAction) -> Void
    let fallback: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        context.coordinator.makeView(resource: resource, name: "documentTools", label: state.language("稿件工具", "Note tools"))
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.render()
    }

    static func dismantleNSView(_ web: WKWebView, coordinator: Coordinator) { coordinator.detach(web) }

    @MainActor final class Coordinator: LocalWebBridge {
        var parent: DocumentToolsWeb
        private var last: Payload?
        init(_ parent: DocumentToolsWeb) { self.parent = parent }

        override func render() {
            guard ready, let web, last != parent.state else { return }
            last = parent.state
            web.underPageBackgroundColor = NSColor(Ink(dark: parent.state.dark).paper)
            do {
                let payload = try JSONSerialization.jsonObject(with: JSONEncoder().encode(parent.state))
                web.callAsyncJavaScript("window.renderDocumentTools(state)", arguments: ["state": payload],
                                        in: nil, in: .page) { [weak self] result in
                    if case .failure = result { self?.fail() }
                }
            } catch { fail() }
        }

        override func receive(_ body: [String: Any]) {
            guard parent.state.status != .unavailable, body["entry"] as? String == parent.state.entry else { return }
            switch body["action"] as? String {
            case "pin": parent.perform(.pin)
            case "find": parent.perform(.find)
            case "source": parent.perform(.source)
            case "export": parent.perform(.export)
            default: break
            }
        }

        override func fallback() { parent.fallback() }
    }
}
