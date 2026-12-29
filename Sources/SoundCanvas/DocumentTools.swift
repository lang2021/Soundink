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

    var englishName: String {
        switch self {
        case .saved: "All changes saved"
        case .unavailable: "Note not created yet"
        case .dirty: "Unsaved changes, saved when leaving the text"
        case .external: "The note on disk has changed"
        case .failed: "Save failed, draft retained"
        }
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

struct WindowPinButton: View {
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    @Binding var windowPinned: Bool

    var body: some View {
        ToolButton(windowPinned ? ui("取消窗口置顶", "Stop keeping window on top") : ui("窗口置顶", "Keep window on top"),
                   windowPinned ? "pin.fill" : "pin") { windowPinned.toggle() }
            .accessibilityAddTraits(windowPinned ? .isSelected : [])
    }
}

struct DocumentTools: View {
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    @Binding var windowPinned: Bool
    let entry: String
    let dark: Bool
    let source: Bool
    let finding: Bool
    let status: SaveStatus
    let perform: (DiaryAction) -> Void

    private var statusLabel: String { ui(status.indicator.name,status.englishName) }

    var body: some View {
        HStack(spacing: 1) {
            Image(systemName: status.indicator.icon).buttonHint(statusLabel)
                .accessibilityLabel(statusLabel).frame(width: 28)
                .opacity(status == .unavailable ? 0.36 : 1)
            WindowPinButton(windowPinned: $windowPinned)
            Group {
                ToolButton(ui("篇内查找 ⌘F", "Find in note ⌘F"), "magnifyingglass") { perform(.find) }
                    .background(finding ? Color.primary.opacity(0.065) : .clear, in: RoundedRectangle(cornerRadius: 5))
                ToolButton(source ? ui("返回排版视图 ⇧⌘M", "Show formatted text ⇧⌘M") : ui("查看 Markdown 源码 ⇧⌘M", "View Markdown source ⇧⌘M"),
                           source ? "text.alignleft" : "chevron.left.forwardslash.chevron.right") { perform(.source) }
                    .background(source ? Color.primary.opacity(0.065) : .clear, in: RoundedRectangle(cornerRadius: 5))
                ToolButton(ui("导出 Markdown…", "Export Markdown…"), "square.and.arrow.up") { perform(.export) }
            }
            .disabled(status == .unavailable)
            .opacity(status == .unavailable ? 0.36 : 1)
        }
        .foregroundStyle(Ink(dark: dark).secondary)
        .environment(\.colorScheme, dark ? .dark : .light)
    }
}

struct DocumentToolsWeb: NSViewRepresentable {
    struct Payload: Encodable, Equatable {
        let entry: String
        let dark, windowPinned, source, finding: Bool
        let status: SaveStatus
        var language: InterfaceLanguage = .zh
    }

    var resource = Bundle.main.url(forResource: "Sidebar", withExtension: "html")
    let state: Payload
    let toggleWindowPin: () -> Void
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
            guard body["entry"] as? String == parent.state.entry, let action = body["action"] as? String else { return }
            if action == "pin" { parent.toggleWindowPin(); return }
            guard parent.state.status != .unavailable else { return }
            switch action {
            case "find": parent.perform(.find)
            case "source": parent.perform(.source)
            case "export": parent.perform(.export)
            default: break
            }
        }

        override func fallback() { parent.fallback() }
    }
}
