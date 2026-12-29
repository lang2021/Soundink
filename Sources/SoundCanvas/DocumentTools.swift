import SwiftUI

enum SaveStatus {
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
