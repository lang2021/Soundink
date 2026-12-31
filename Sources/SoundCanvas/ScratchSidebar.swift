import SwiftUI
import WebKit

/// Only display fields cross into WebKit. Swift owns the current draft, file URLs and actions.
struct SidebarState: Encodable, Equatable {
    struct Row: Encodable, Equatable {
        let id: String
        let title: String
        let detail: String
        let time: String
        let pinned: Bool
        var depth = 0
        var expanded: Bool?
        var movable = true
        var hasRecording = false
    }

    var rows: [Row]
    let selected: String?
    let active: String?
    let dark: Bool
    let locked: Bool
    let showing: Bool
    let query: String
    let searching: Bool
    let focus: Int
    let listFocus: Int
    var language: InterfaceLanguage = .zh
    var recent = false
    var foldersEnabled = true
    var count: Int?
    var directory = ""
    var epoch = 0
    var git = VersionControlState()

    enum Action: String { case settings, versions, commit, newFolder, folder, move, mode, newNote, search, query, escape, select, enter, menu, folderMenu }

    func validate(_ body: [String: Any]) -> (Action, String)? {
        guard !locked, let raw = body["action"] as? String, let action = Action(rawValue: raw),
              body["epoch"] as? Int == epoch, let value = body["value"] as? String else { return nil }
        switch action {
        case .menu, .select, .enter:
            guard rows.contains(where: { $0.id == value && $0.expanded == nil }) else { return nil }
        case .query:
            guard showing else { return nil }
        case .folder, .folderMenu:
            guard foldersEnabled, !recent, query.isEmpty, rows.contains(where: { $0.id == value && $0.expanded != nil }) else { return nil }
        case .move:
            guard foldersEnabled, !recent, query.isEmpty, !searching, let target = body["target"] as? String,
                  rows.contains(where: { $0.id == value && $0.expanded == nil && $0.movable }),
                  target.isEmpty || rows.contains(where: { $0.id == target && $0.expanded != nil }),
                  (value as NSString).deletingLastPathComponent != target else { return nil }
        case .newFolder:
            guard foldersEnabled, value.isEmpty else { return nil }
        case .versions, .commit:
            guard value.isEmpty, git.enabled, !git.busy, action != .commit || (git.initialized && git.count > 0) else { return nil }
        case .settings, .mode, .newNote, .search, .escape:
            guard value.isEmpty else { return nil }
        }
        return (action, value)
    }
}

struct ScratchSidebar: NSViewRepresentable {
    var resource = Bundle.main.url(forResource: "Sidebar", withExtension: "html")
    var state: SidebarState
    let perform: (SidebarState.Action, String, SidebarMenuAnchor?) -> Void
    let fallback: () -> Void
    var move: (String, String) -> Void = { _, _ in }
    var batchMove: ([String], String) -> Void = { _, _ in }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        context.coordinator.makeView(resource: resource, name: "sidebar", label: "笔记侧栏")
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        let bridge = context.coordinator
        bridge.parent = self
        bridge.render()
    }

    static func dismantleNSView(_ web: WKWebView, coordinator: Coordinator) {
        coordinator.detach(web)
    }

    @MainActor final class Coordinator: LocalWebBridge {
        var parent: ScratchSidebar
        private var last: SidebarState?

        init(_ parent: ScratchSidebar) { self.parent = parent }

        override func render() {
            guard ready, let web else { return }
            var state = parent.state
            state.epoch = last?.epoch ?? 0
            guard state != last else { return }
            // Ignore queued actions from a previous recording, query session or selection.
            if last?.foldersEnabled != state.foldersEnabled || last?.directory != state.directory ||
                last?.recent != state.recent || last?.git.root != state.git.root || last?.git.enabled != state.git.enabled ||
                last?.locked != state.locked || last?.showing != state.showing || last?.selected != state.selected {
                state.epoch += 1
            }
            let requestFocus = (state.showing && state.focus != last?.focus)
                || (last != nil && state.listFocus != last?.listFocus)
            // Selection and recording status changes do not need another copy of the diary library.
            let updateRows = last?.rows != state.rows
            last = state
            if !updateRows { state.rows = [] }
            if requestFocus { web.window?.makeFirstResponder(web) }
            web.underPageBackgroundColor = NSColor(Ink(dark: state.dark).sidebar)
            do {
                let data = try JSONEncoder().encode(state)
                let payload = try JSONSerialization.jsonObject(with: data)
                web.callAsyncJavaScript("window.renderSidebar(state, updateRows)",
                                        arguments: ["state": payload, "updateRows": updateRows],
                                        in: nil, in: .page) { [weak self] result in
                    if case .failure = result { self?.fail() }
                }
            } catch { fail() }
        }

        override func receive(_ body: [String: Any]) {
            guard let (action, value) = last?.validate(body) else { return }
            if action == .move, let target = body["target"] as? String {
                if let ids = body["ids"] as? [String], ids.count > 1 {
                    guard let state = last, ids.first == value, Set(ids).count == ids.count,
                          ids.allSatisfy({ id in
                              state.rows.contains { $0.id == id && $0.expanded == nil && $0.movable }
                          }) else { return }
                    parent.batchMove(ids, target)
                } else { parent.move(value, target) }
            } else if action == .menu || action == .folderMenu {
                guard let web, let anchor = SidebarMenuAnchor(body, in: web) else { return }
                parent.perform(action, value, anchor)
            } else { parent.perform(action, value, nil) }
        }

        override func fallback() { parent.fallback() }
    }
}

struct SidebarMenuAnchor {
    let click: CGPoint
    let windowFrame: CGRect

    init(click: CGPoint, windowFrame: CGRect) {
        self.click = click
        self.windowFrame = windowFrame
    }

    @MainActor init?(_ body: [String: Any], in web: WKWebView) {
        guard let x = body["x"] as? Double, let y = body["y"] as? Double,
              (0...1).contains(x), (0...1).contains(y),
              let window = web.window, let content = window.contentView else { return nil }
        let point = CGPoint(x: web.bounds.minX + x * web.bounds.width,
                            y: web.bounds.minY + (web.isFlipped ? y : 1 - y) * web.bounds.height)
        click = window.convertPoint(toScreen: web.convert(point, to: nil))
        windowFrame = window.convertToScreen(content.convert(content.bounds, to: nil))
    }

    // NSMenu expects the upper left corner in unflipped screen coordinates.
    func origin(for size: CGSize) -> CGPoint {
        let area = windowFrame.insetBy(dx: 8, dy: 8)
        let x = click.x + 5 + size.width <= area.maxX ? click.x + 5 : click.x - size.width - 5
        let y = click.y - 3 - size.height >= area.minY ? click.y - 3 : click.y + size.height + 3
        return CGPoint(x: max(area.minX, min(x, area.maxX - size.width)),
                       y: min(area.maxY, max(y, area.minY + size.height)))
    }
}

@MainActor
final class SidebarMenu: NSObject {
    private let pin: () -> Void
    private let rename: () -> Void
    private let copy: () -> Void
    private let trash: () -> Void
    var extra: (String, () -> Void)?

    init(pin: @escaping () -> Void, rename: @escaping () -> Void, copy: @escaping () -> Void, trash: @escaping () -> Void) {
        self.pin = pin
        self.rename = rename
        self.copy = copy
        self.trash = trash
    }

    func items(pinned: Bool, canCopy: Bool, canTrash: Bool, folder: Bool = false) -> NSMenu {
        let ui = InterfaceLanguage.current
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ symbol: String, _ action: Selector) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            return item
        }
        _ = add(pinned ? ui("取消置顶", "Unpin") : ui("置顶", "Pin"), pinned ? "pin.slash" : "pin", #selector(toggle))
        add(ui("重命名…", "Rename…"), "pencil", #selector(renameItem)).isEnabled = canTrash
        if canCopy {
            let title = folder ? ui("复制文件夹路径", "Copy folder path") : ui("复制文件路径", "Copy file path")
            _ = add(title, "doc.on.doc", #selector(copyFile))
        }
        if let extra { _ = add(extra.0, "square.on.square", #selector(extraAction)) }
        menu.addItem(.separator())
        let remove = add(ui("移到废纸篓…", "Move to Trash…"), "trash", #selector(moveToTrash))
        remove.isEnabled = canTrash
        if canTrash {
            remove.attributedTitle = NSAttributedString(string: remove.title, attributes: [.foregroundColor: NSColor.systemRed])
        }
        return menu
    }

    func show(at anchor: SidebarMenuAnchor, pinned: Bool, canCopy: Bool, canTrash: Bool, folder: Bool = false) {
        let menu = items(pinned: pinned, canCopy: canCopy, canTrash: canTrash, folder: folder)
        menu.popUp(positioning: nil, at: anchor.origin(for: menu.size), in: nil)
    }

    @objc private func extraAction() { extra?.1() }
    @objc private func toggle() { pin() }
    @objc private func renameItem() { rename() }
    @objc private func copyFile() { copy() }
    @objc private func moveToTrash() { trash() }
}
