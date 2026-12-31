import SwiftUI

enum PaperTheme: String, CaseIterable {
    case light = "浅色"
    case dark = "深色"
    case system = "跟随系统"

    var scheme: ColorScheme? {
        switch self {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil
        }
    }
}

struct Ink {
    let dark: Bool
    var colors: [String: String] = [:]
    func override(_ key: String) -> Color? {
        guard let hex = colors[(dark ? "dark:" : "light:") + key],
              let value = Int(hex.dropFirst(), radix: 16) else { return nil }
        return color(value, value)
    }
    private func color(_ light: Int, _ night: Int) -> Color {
        let n = dark ? night : light
        return Color(.sRGB, red: Double(n >> 16) / 255, green: Double(n >> 8 & 255) / 255,
                     blue: Double(n & 255) / 255, opacity: 1)
    }
    var paper: Color { override("bg") ?? color(0xffffff, 0x161413) }
    var sidebar: Color { override("bg-secondary") ?? color(0xfafaf9, 0x0e0c0b) }
    var text: Color { override("text") ?? color(0x1c1917, 0xfafaf9) }
    var secondary: Color { override("text-muted") ?? color(0x78716c, 0xa8a29e) }
    var line: Color { override("border") ?? text.opacity(0.09) }
    var signal: Color { override("accent") ?? color(0x00846d, 0x64efce) }
    var rule: some View { line.frame(height: 1) }
}

struct ToolButton: View {
    let name: String
    let icon: String
    let action: () -> Void
    @State private var hovered = false

    init(_ name: String, _ icon: String, action: @escaping () -> Void) {
        self.name = name
        self.icon = icon
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .frame(width: 28, height: 28)
                .background(.primary.opacity(hovered ? 0.065 : 0), in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).buttonHint(name).accessibilityLabel(name)
        .onHover { hovered = $0 }
    }
}

struct LibrarySidebar: View {
    @ObservedObject var library: LibrarySearch
    @ObservedObject var versions: FolderVersionModel
    let generation: Int
    let enter: (String) -> Void
    let copyPath: (Entry) -> Void
    let canTrash: (Entry) -> Bool
    let trash: (Entry) -> Void
    let rename: (String, Bool) -> Void
    let copyFolder: (String) -> Void
    let canTrashFolder: (String) -> Bool
    let trashFolder: (String) -> Void
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    @AppStorage("scratchSidebar") private var scratch = true
    @State private var previews: [String: JournalPreview] = [:]
    @State private var failed = false
    @State private var cursor: String?
    @FocusState private var listFocused: Bool
    let allEntries: [Entry]
    private var entries: [Entry] { library.recentOnly ? allEntries : allEntries.filter { !$0.isExternal } }
    let selected: String?
    let active: String?
    let locked: Bool
    let pausedID: String?
    let ink: Ink
    let settings: () -> Void
    let select: (String) -> Void
    let newNote: () -> Void
    let newFolder: () -> Void
    let move: (String, String) -> Void
    var duplicate: (Entry) -> Void = { _ in }
    var batchMove: ([String], String) -> Void = { _, _ in }
    var liftFolder: (String) -> Void = { _ in }
    @State private var dragPrefix = UUID().uuidString
    @State private var dropTarget: String?

    private func drop(_ values: [String], into folder: String) -> Bool {
        guard library.browsing, !locked, let value = values.first, value.hasPrefix(dragPrefix) else { return false }
        let id = String(value.dropFirst(dragPrefix.count))
        guard let entry = rows.first(where: { $0.id == id }), canTrash(entry),
              NoteDirectory.parent(of: entry) != folder else { return false }
        move(id, folder)
        return true
    }

    private var rows: [Entry] { library.visible(entries) }

    private struct Request: Equatable {
        let query: String
        let generation: Int
        let urls: [URL]
    }

    private func navigate(_ direction: Int, fromField: Bool = false) {
        let items = rows
        guard !locked, !items.isEmpty else { return }
        let from = fromField ? nil : cursor ?? selected
        let start = items.firstIndex { $0.id == from } ?? (direction > 0 ? -1 : items.count)
        cursor = items[min(items.count - 1, max(0, start + direction))].id
        listFocused = true
    }

    private func openResult(fromField: Bool = false) {
        guard !locked, let first = rows.first else { return }
        let id = fromField ? nil : cursor ?? selected
        enter(rows.first { $0.id == id }?.id ?? first.id)
    }

    private func escape() {
        if !library.query.isEmpty { library.query = "" }
        else { library.close() }
        if library.showing { library.open() }
        else if scratch { library.listFocus += 1 }
        else { listFocused = true }
    }

    var body: some View {
        let visible = library.outline(entries)
        VStack(spacing: 0) {
            Color.clear.frame(height: 40)
            if scratch {
                scratchPanel(visible)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                nativePanel(visible)
            }
            if failed {
                Text(ui("侧栏加载失败，已切回原生版", "Using the built-in sidebar")).font(.caption)
                    .foregroundStyle(ink.secondary).padding(6)
            }
            if !scratch {
                ink.rule
                HStack(spacing: 4) {
                    if versions.info.enabled {
                        ToolButton(ui("版本管理", "Version management"), "point.3.connected.trianglepath.dotted") { versions.open() }
                        Text(String(versions.info.count)).font(.caption).foregroundStyle(ink.secondary)
                    }
                    Spacer(minLength: 0)
                    if versions.info.enabled && versions.info.initialized {
                        ToolButton(ui("提交更改", "Commit changes"), "checkmark.circle") { versions.open(commit: true) }
                            .disabled(versions.info.count == 0 || versions.info.busy)
                    }
                    ToolButton(ui("设置", "Settings"), "slider.horizontal.3", action: settings)
                }
                .disabled(locked).padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 10)
            }
        }
        .foregroundStyle(ink.text)
        .background(ink.sidebar)
        .onChange(of: library.recentOnly) { cursor = nil }
        .onChange(of: scratch) { if scratch { failed = false } }
        .onChange(of: library.focus) { listFocused = false }
        .task(id: Request(query: library.query, generation: generation, urls: entries.map { $0.current ?? $0.audio })) {
            let query = library.query
            library.searching = !query.isEmpty
            guard !query.isEmpty else { return }
            let early = LibrarySearch.headlines(query, in: entries, previews: previews)
            library.headlineHits = early
            library.hits = early
            cursor = nil
            do { try await Task.sleep(for: .milliseconds(130)) } catch { return }
            let matches = await LibrarySearch.matches(query, in: entries)
            guard !Task.isCancelled, query == library.query else { return }
            library.hits = early.union(matches)
            library.searching = false
        }
    }

    private func scratchPanel(_ visible: [LibraryItem]) -> some View {
        let items = visible.map { item -> SidebarState.Row in
            guard let entry = item.entry else {
                return SidebarState.Row(id: item.id, title: (item.id as NSString).lastPathComponent,
                                        detail: "", time: "", pinned: library.pinned.contains(item.id), depth: item.depth,
                                        expanded: item.expanded, movable: false)
            }
            let preview = previews[entry.id]
            let paused = entry.id == pausedID
            return SidebarState.Row(id: entry.id, title: paused ? ui("已暂停 · 可继续录音", "Paused · Resume recording") : preview?.title == entry.started ? ui.date(entry.started) : preview?.title ?? ui.date(entry.started),
                                    detail: paused ? "" : preview?.detail ?? "",
                                    time: entry.status == "markdown" ? entry.original.lastPathComponent : ui.date(entry.shortTime),
                                    pinned: library.pinned.contains(entry.id), depth: item.depth, movable: canTrash(entry),
                                    hasRecording: paused || entry.status == "audio" || preview?.hasRecording == true)
        }
        let state = SidebarState(rows: items, selected: selected, active: active, dark: ink.dark,
                                 locked: locked, showing: library.showing, query: library.query,
                                 searching: library.searching, focus: library.focus, listFocus: library.listFocus,
                                 language: ui, recent: library.recentOnly,
                                 foldersEnabled: library.foldersEnabled,
                                 count: library.browsing ? entries.count : visible.count, directory: library.creationDirectory ?? "", git: versions.info.root == FolderVersions.canonical(Entry.root).path ? versions.info : VersionControlState())
        return ScratchSidebar(state: state, perform: handle, fallback: {
            failed = true
            scratch = false
        }, move: move, batchMove: batchMove)
        .task(id: Request(query: "", generation: generation, urls: entries.map { $0.current ?? $0.audio })) {
            let updated = await Self.loadPreviews(entries)
            if !Task.isCancelled { previews = updated }
        }
    }

    private nonisolated static func loadPreviews(_ entries: [Entry]) async -> [String: JournalPreview] {
        var previews = [String: JournalPreview]()
        for entry in entries {
            if Task.isCancelled { break }
            previews[entry.id] = JournalPreview(entry)
        }
        return previews
    }

    private func handle(_ action: SidebarState.Action, _ value: String, _ anchor: SidebarMenuAnchor?) {
        guard !locked else { return }
        switch action {
        case .settings: settings()
        case .versions: versions.open()
        case .commit: versions.open(commit: true)
        case .mode: library.recentOnly.toggle()
        case .search:
            if library.showing { library.close() } else { library.open() }
        case .escape:
            escape()
        case .query:
            guard library.showing, library.query != value else { return }
            library.searching = !value.isEmpty
            library.query = value
        case .newNote: newNote()
        case .newFolder: newFolder()
        case .folder: library.toggleFolder(value)
        case .move: break // Handled by the two-argument bridge callback.
        case .enter: enter(value)
        case .select: select(value)
        case .folderMenu:
            guard let anchor, library.browsing, library.folders.contains(value) else { return }
            let owner = SidebarMenu(pin: { library.toggle(value) }, rename: { rename(value, true) },
                                    copy: { copyFolder(value) }, trash: { trashFolder(value) })
            if value.contains("/"), canTrashFolder(value) {
                owner.extra = (ui("移到上级文件夹", "Move to Parent Folder"), { liftFolder(value) })
            }
            withExtendedLifetime(owner) {
                owner.show(at: anchor, pinned: library.pinned.contains(value),
                           canCopy: true, canTrash: canTrashFolder(value), folder: true)
            }
        case .menu:
            guard let anchor, let entry = entries.first(where: { $0.id == value }) else { return }
            // NSMenuItem.target is weak. Retain its owner until tracking ends in release builds.
            let owner = SidebarMenu(pin: { library.toggle(value) }, rename: { rename(value, false) },
                                    copy: { copyPath(entry) }, trash: { trash(entry) })
            if entry.current != nil {
                owner.extra = (entry.isExternal ? ui("保存副本到笔记库", "Save Copy to Library") : ui("创建副本", "Duplicate"),
                               { duplicate(entry) })
            }
            withExtendedLifetime(owner) {
                owner.show(at: anchor, pinned: library.pinned.contains(value),
                           canCopy: entry.current != nil, canTrash: canTrash(entry))
            }
        }
    }

    private func nativeNote(_ entry: Entry) -> some View {
        let pinned = library.pinned.contains(entry.id)
        return LibraryRow(entry: entry, ink: ink, selected: selected == entry.id,
                   active: selected == entry.id ? active : (entry.id == pausedID ? ui("已暂停 · 可继续录音", "Paused · Resume recording") : nil),
                   locked: locked, pinned: pinned, generation: generation,
                   focused: listFocused && (cursor ?? selected) == entry.id) { id in
            cursor = id
            listFocused = true
            select(id)
        }
        .contextMenu {
            if !locked {
                Button(pinned ? ui("取消置顶", "Unpin") : ui("置顶", "Pin"), systemImage: pinned ? "pin.slash" : "pin") {
                    library.toggle(entry.id)
                }
                Button(ui("重命名…", "Rename…"), systemImage: "pencil") {
                    rename(entry.id, false)
                }.disabled(!canTrash(entry))
                if entry.current != nil {
                    Button(ui("复制文件路径", "Copy file path"), systemImage: "doc.on.doc") { copyPath(entry) }
                }
                Divider()
                Button(ui("移到废纸篓…", "Move to Trash…"), systemImage: "trash", role: .destructive) {
                    trash(entry)
                }.disabled(!canTrash(entry))
            }
        }
    }

    @ViewBuilder private func nativePanel(_ visible: [LibraryItem]) -> some View {
        HStack(spacing: 6) {
            Button { library.recentOnly.toggle() } label: {
                HStack(spacing: 4) {
                    Text(library.recentOnly ? ui("最近打开", "Recent") : ui("笔记", "Notes")).font(.system(size: 15, weight: .semibold))
                    Image(systemName: "arrow.up.arrow.down").font(.system(size: 10))
                }.fixedSize()
            }.buttonStyle(.plain).disabled(locked).buttonHint(library.recentOnly ? ui("切换到笔记", "Show notes") : ui("切换到最近打开", "Show recent notes"))
            Text("\(library.browsing ? entries.count : visible.count)").monospacedDigit().font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ink.secondary).padding(.horizontal, 5).padding(.vertical, 2)
                    .background(ink.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
            Spacer(minLength: 0)
            ToolButton(ui("搜索全部笔记 ⇧⌘F", "Search notes ⇧⌘F"), "magnifyingglass") {
                if library.showing { library.close() } else { library.open() }
            }.disabled(locked).opacity(locked ? 0.4 : 1)
            Group {
                if library.foldersEnabled {
                    Menu {
                        Button(ui("新建笔记", "New Note"), systemImage: "square.and.pencil", action: newNote)
                        Button(ui("新建文件夹", "New Folder"), systemImage: "folder.badge.plus", action: newFolder)
                    } label: {
                        Image(systemName: "plus").frame(width: 28, height: 28)
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel(ui("新建笔记或文件夹", "New Note or Folder"))
                } else {
                    ToolButton(ui("新建笔记", "New Note"), "plus", action: newNote)
                }
            }
            .disabled(locked).opacity(locked ? 0.4 : 1)
        }
        .padding(.leading, 16).padding(.trailing, 10).frame(height: 40)
        .background(ink.text.opacity(dropTarget == "" ? 0.09 : 0))
        .dropDestination(for: String.self) { values, _ in drop(values, into: "") }
            isTargeted: { dropTarget = $0 ? "" : nil }
        if library.showing {
            HStack(spacing: 4) {
                QueryField(hint: ui("搜索日期、标题或正文", "Search dates, titles or text"), value: $library.query, focus: library.focus,
                           submit: { _ in openResult(fromField: true) }, escape: escape,
                           move: { navigate($0, fromField: true) })
                ToolButton(ui("清空或退出搜索", "Clear or close search"), "xmark.circle.fill", action: escape)
                    .foregroundStyle(ink.secondary)
            }
            .padding(.leading, 9).padding(.trailing, 2)
            .background(ink.text.opacity(0.055), in: RoundedRectangle(cornerRadius: 6))
            .padding(.horizontal, 10).padding(.bottom, 9)
        }
        ink.rule
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    if visible.isEmpty && library.query.isEmpty && library.recentOnly {
                        Text(ui("还没有打开过笔记", "No recent notes")).foregroundStyle(ink.secondary).padding(.top, 24)
                    }
                    if visible.isEmpty && !library.query.isEmpty {
                        Text(library.searching ? ui("正在搜索…", "Searching…") : ui("没有匹配的笔记", "No matching notes"))
                            .font(.callout).foregroundStyle(ink.secondary).padding(.top, 24)
                    }
                    ForEach(visible) { item in
                        Group {
                            if let entry = item.entry {
                                if library.browsing && canTrash(entry) {
                                    nativeNote(entry).draggable(dragPrefix + entry.id)
                                } else {
                                    nativeNote(entry)
                                }
                            } else {
                                Button {
                                    library.toggleFolder(item.id)
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: item.expanded == true ? "chevron.down" : "chevron.right")
                                            .font(.caption).frame(width: 14)
                                        Image(systemName: "folder")
                                        Text((item.id as NSString).lastPathComponent).lineLimit(1)
                                        Spacer(minLength: 0)
                                        if library.pinned.contains(item.id) {
                                            Image(systemName: "pin.fill").font(.caption)
                                        }
                                    }.padding(7).contentShape(Rectangle())
                                }
                                .foregroundStyle(ink.secondary).buttonStyle(.plain).disabled(locked)
                                .background(ink.text.opacity(dropTarget == item.id ? 0.12 : library.creationDirectory == item.id ? 0.05 : 0),
                                            in: RoundedRectangle(cornerRadius: 6))
                                .contextMenu {
                                    if !locked {
                                        let pinned = library.pinned.contains(item.id)
                                        Button(pinned ? ui("取消置顶", "Unpin") : ui("置顶", "Pin"),
                                               systemImage: pinned ? "pin.slash" : "pin") { library.toggle(item.id) }
                                        Button(ui("重命名…", "Rename…"), systemImage: "pencil") {
                                            rename(item.id, true)
                                        }.disabled(!canTrashFolder(item.id))
                                        Button(ui("复制文件夹路径", "Copy folder path"), systemImage: "doc.on.doc") {
                                            copyFolder(item.id)
                                        }
                                        Divider()
                                        Button(ui("移到废纸篓…", "Move to Trash…"), systemImage: "trash", role: .destructive) {
                                            trashFolder(item.id)
                                        }.disabled(!canTrashFolder(item.id))
                                    }
                                }
                                .dropDestination(for: String.self) { values, _ in drop(values, into: item.id) }
                                    isTargeted: { dropTarget = $0 ? item.id : nil }
                            }
                        }
                        .padding(.leading, CGFloat(min(item.depth, 7) * 12))
                        .id(item.id)
                    }
                }
                .padding(6).slimScrollContent()
            }
            .focusable(!locked).focused($listFocused).focusEffectDisabled()
            .onKeyPress(.upArrow) { navigate(-1); return .handled }
            .onKeyPress(.downArrow) { navigate(1); return .handled }
            .onKeyPress(.return) { openResult(); return .handled }
            .onKeyPress(.escape) { escape(); return .handled }
            .onChange(of: cursor) { if let cursor { proxy.scrollTo(cursor) } }
            .onChange(of: library.listFocus) {
                cursor = selected
                listFocused = true
                if let selected { proxy.scrollTo(selected) }
            }
            .onChange(of: selected) { _, id in
                if let id { proxy.scrollTo(id) }
            }
            .onAppear {
                if let selected { proxy.scrollTo(selected) }
            }
        }
    }
}

private struct LibraryRow: View {
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    let entry: Entry
    let ink: Ink
    let selected: Bool
    let active: String?
    let locked: Bool
    @State private var hovered = false
    @State private var preview: JournalPreview?
    let pinned: Bool
    let generation: Int
    let focused: Bool
    let select: (String) -> Void

    var body: some View {
        Button {
            if !locked { select(entry.id) }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    let recorded = entry.status == "audio" || preview?.hasRecording == true || active != nil
                    Image(systemName: recorded ? "waveform" : "doc.text")
                        .foregroundStyle(ink.secondary)
                        .accessibilityLabel(recorded ? ui("录音笔记", "Recorded note") : ui("文本笔记", "Text note"))
                    if pinned {
                        Image(systemName: "pin.fill").font(.caption2).foregroundStyle(ink.secondary)
                    }
                    if let active {
                        Text(active)
                    } else {
                        Text(verbatim: preview?.title == entry.started ? ui.date(entry.started) : preview?.title ?? ui.date(entry.started))
                    }
                }
                .font(.system(size: 14, weight: .medium)).foregroundStyle(ink.text)
                HStack(spacing: 7) {
                    Text(ui.date(entry.shortTime)).monospacedDigit().fixedSize()
                    if active == nil {
                        Text(verbatim: preview?.detail ?? "").truncationMode(.tail)
                        if entry.status == "markdown" {
                            Text(verbatim: entry.original.lastPathComponent).font(.caption).lineLimit(1)
                        }
                    }
                }
                .font(.system(size: 12)).foregroundStyle(ink.secondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).frame(height: 56)
            .background(ink.text.opacity(selected ? 0.075 : hovered && !locked ? 0.04 : 0),
                        in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(focused ? ink.secondary : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .disabled(locked).opacity(locked && active == nil ? 0.42 : 1)
        .allowsHitTesting(!locked).accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { hovered = $0 }
        .task(id: "\(generation):\(entry.current?.path ?? "")") {
            let value = await Task.detached(priority: .utility) { JournalPreview(entry) }.value
            if !Task.isCancelled { preview = value }
        }
    }
}

struct SidebarSplit: View {
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    let ink: Ink
    let width: CGFloat
    let limit: CGFloat
    @Binding var storedWidth: Double

    var body: some View {
        ResizeGrip(color: NSColor(ink.secondary), base: NSColor(ink.line), initial: width,
                   help: ui("拖动调整侧栏，双击恢复默认宽度", "Drag to resize. Double-click to reset."),
                   change: { value, _ in storedWidth = min(limit, max(194, value)) },
                   reset: { storedWidth = 256 })
            .frame(width: 12)
    }
}

/// An AppKit cursor rectangle has a stable owner between WebKit and NSTextView.
/// Never push/pop a global cursor from a SwiftUI hover callback.
struct ResizeGrip: NSViewRepresentable {
    let color: NSColor
    var base: NSColor = .clear
    var scale: CGFloat = 1
    let initial: CGFloat
    let help: String
    let change: (CGFloat, Bool) -> Void
    let reset: () -> Void

    func makeNSView(context: Context) -> Grip { Grip() }
    func updateNSView(_ view: Grip, context: Context) {
        view.config = self
        view.toolTip = help
        view.needsDisplay = true
    }

    final class Grip: NSView {
        var config: ResizeGrip?
        var start: (CGFloat, CGFloat)?
        var hovered = false
        private var area: NSTrackingArea?
        override func resetCursorRects() {
            super.resetCursorRects()
            addCursorRect(visibleRect, cursor: .resizeLeftRight)
        }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            guard area == nil else { return }
            let next = NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved, .cursorUpdate],
                                      owner: self)
            addTrackingArea(next)
            area = next
        }
        override func cursorUpdate(with event: NSEvent) { NSCursor.resizeLeftRight.set() }
        override func mouseEntered(with event: NSEvent) {
            hovered = true
            needsDisplay = true
            NSCursor.resizeLeftRight.set()
        }
        override func mouseMoved(with event: NSEvent) {
            // SwiftUI and the adjacent WebKit tracking area may update the cursor
            // during the same event. Resolve ownership after dispatch, in bounds only.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window, window.isKeyWindow,
                      visibleRect.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) else { return }
                NSCursor.resizeLeftRight.set()
            }
        }
        override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }
        override func draw(_ dirtyRect: NSRect) {
            guard let config else { return }
            let active = hovered || start != nil
            (active ? config.color.withAlphaComponent(0.5) : config.base).setFill()
            let thickness: CGFloat = active ? 2 : 1
            NSRect(x: floor(bounds.midX - thickness / 2), y: 0, width: thickness, height: bounds.height).fill()
        }
        // A first drag in a background window should resize it immediately.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            guard let config else { return }
            if event.clickCount == 2 { config.reset(); return }
            start = (event.locationInWindow.x, config.initial)
        }
        private func drag(_ event: NSEvent, final: Bool) {
            guard let (x, initial) = start, let config else { return }
            let dx = convert(event.locationInWindow, from: nil).x
                - convert(NSPoint(x: x, y: event.locationInWindow.y), from: nil).x
            if !final { moved = true; NSCursor.resizeLeftRight.set() }
            config.change(initial + dx * config.scale, final)
            needsDisplay = true
        }
        override func mouseDragged(with event: NSEvent) { drag(event, final: false) }
        override func mouseUp(with event: NSEvent) {
            if let start, start.0 != event.locationInWindow.x || moved { drag(event, final: true) }
            start = nil
            needsDisplay = true
            moved = false
            window?.invalidateCursorRects(for: self)
        }
        private var moved = false
    }
}
