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
    private func color(_ light: Int, _ night: Int) -> Color {
        let n = dark ? night : light
        return Color(.sRGB, red: Double(n >> 16) / 255, green: Double(n >> 8 & 255) / 255,
                     blue: Double(n & 255) / 255, opacity: 1)
    }
    var paper: Color { color(0xffffff, 0x161413) }
    var sidebar: Color { color(0xfafaf9, 0x0e0c0b) }
    var text: Color { color(0x1c1917, 0xfafaf9) }
    var secondary: Color { color(0x78716c, 0xa8a29e) }
    var line: Color { text.opacity(0.09) }
    var signal: Color { color(0x00846d, 0x64efce) }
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
        .buttonStyle(.plain).help(name).accessibilityLabel(name)
        .onHover { hovered = $0 }
    }
}

struct LibrarySidebar: View {
    @ObservedObject var library: LibrarySearch
    @ObservedObject var reading: ReadingPreferences
    @State private var expanded = false
    @State private var settingsFailed = false
    let generation: Int
    let enter: (String) -> Void
    let copyPath: (Entry) -> Void
    @AppStorage("scratchSidebar") private var scratch = true
    @State private var previews: [String: JournalPreview] = [:]
    @State private var failed = false
    @State private var cursor: String?
    @FocusState private var listFocused: Bool
    let entries: [Entry]
    let selected: String?
    let active: String?
    let locked: Bool
    let ink: Ink
    @Binding var theme: PaperTheme
    let select: (String) -> Void
    let start: () -> Void
    let openDirectory: () -> Void

    private var rows: [Entry] { library.visible(entries) }

    private struct Request: Equatable {
        let query: String
        let generation: Int
        let urls: [URL]
    }

    private func navigate(_ direction: Int, fromField: Bool = false) {
        let items = rows
        guard !locked, !items.isEmpty, !library.searching else { return }
        let from = fromField ? nil : cursor ?? selected
        let start = items.firstIndex { $0.id == from } ?? (direction > 0 ? -1 : items.count)
        cursor = items[min(items.count - 1, max(0, start + direction))].id
        listFocused = true
    }

    private func openResult(fromField: Bool = false) {
        guard !locked, !library.searching, let first = rows.first else { return }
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
        let visible = rows
        VStack(spacing: 0) {
            Color.clear.frame(height: 40)
            if scratch {
                scratchPanel(visible)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                nativePanel(visible)
            }
            if failed {
                Text("侧栏加载失败，已切回原生版").font(.caption)
                    .foregroundStyle(ink.secondary).padding(6)
            }
            if expanded && !locked {
                ink.rule
                if settingsFailed {
                    NativeReadingControl(preferences: reading).padding(8)
                } else {
                    TypographyWeb(preferences: reading, dark: ink.dark, fallback: { settingsFailed = true })
                        .frame(height: reading.style.width == .custom ? 335 : 302)
                }
            }
            ink.rule
            HStack(spacing: 6) {
                Button(action: openDirectory) {
                    Label("日记文件夹", systemImage: "folder")
                }
                .help("在访达中打开日记文件夹")
                Spacer(minLength: 0)
                Button { expanded.toggle() } label: {
                    Text("Aa").font(.system(size: 14, weight: .medium))
                        .frame(width: 28, height: 28)
                        .background(ink.text.opacity(expanded ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                }
                .help("正文排版").accessibilityLabel("正文排版").disabled(locked)
                Menu {
                    Toggle("使用 Scratch 侧栏", isOn: $scratch)
                    Divider()
                    Picker("外观", selection: $theme) {
                        ForEach(PaperTheme.allCases, id: \.self) { Text($0.rawValue) }
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 15))
                        .frame(width: 28, height: 28)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("外观").help("侧栏与外观 · " + theme.rawValue)
            }
            .buttonStyle(.plain).foregroundStyle(ink.secondary)
            .padding(.leading, 16).padding(.trailing, 10).frame(height: 43)
        }
        .foregroundStyle(ink.text)
        .background(ink.sidebar)
        .onChange(of: scratch) { if scratch { failed = false } }
        .onChange(of: library.focus) { listFocused = false }
        .task(id: Request(query: library.query, generation: generation, urls: entries.map { $0.current ?? $0.audio })) {
            let query = library.query
            library.searching = !query.isEmpty
            guard !query.isEmpty else { return }
            do { try await Task.sleep(for: .milliseconds(130)) } catch { return }
            let matches = await LibrarySearch.matches(query, in: entries)
            guard !Task.isCancelled, query == library.query else { return }
            library.hits = matches
            library.searching = false
            cursor = nil
        }
    }

    private func scratchPanel(_ visible: [Entry]) -> some View {
        let items = visible.map { entry in
            let preview = previews[entry.id]
            return SidebarState.Row(id: entry.id, title: preview?.title ?? entry.started,
                                    detail: preview?.detail ?? "", time: entry.shortTime,
                                    pinned: library.pinned.contains(entry.id))
        }
        let state = SidebarState(rows: items, selected: selected, active: active, dark: ink.dark,
                                 locked: locked, showing: library.showing, query: library.query,
                                 searching: library.searching, focus: library.focus, listFocus: library.listFocus)
        return ScratchSidebar(state: state, perform: handle) {
            failed = true
            scratch = false
        }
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

    private func handle(_ action: SidebarState.Action, _ value: String) {
        guard !locked else { return }
        switch action {
        case .search:
            if library.showing { library.close() } else { library.open() }
        case .escape:
            escape()
        case .query:
            guard library.showing, library.query != value else { return }
            library.searching = !value.isEmpty
            library.query = value
        case .start: start()
        case .enter: enter(value)
        case .select: select(value)
        case .menu:
            guard let entry = entries.first(where: { $0.id == value }) else { return }
            SidebarMenu(pin: { library.toggle(value) }, copy: { copyPath(entry) })
                .show(pinned: library.pinned.contains(value), canCopy: entry.current != nil)
        }
    }

    @ViewBuilder private func nativePanel(_ visible: [Entry]) -> some View {
        HStack(spacing: 6) {
            Text("日记").font(.system(size: 16, weight: .semibold))
            Text("\(visible.count)").monospacedDigit().font(.system(size: 12, weight: .medium))
                .foregroundStyle(ink.secondary).padding(.horizontal, 5).padding(.vertical, 2)
                .background(ink.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
            Spacer()
            ToolButton("搜索全部日记 ⇧⌘F", "magnifyingglass") {
                if library.showing { library.close() } else { library.open() }
            }.disabled(locked)
            ToolButton("新建录音", "plus", action: start).disabled(locked)
        }
        .padding(.leading, 16).padding(.trailing, 10).frame(height: 40)
        if library.showing {
            HStack(spacing: 4) {
                QueryField(hint: "搜索日期、标题或正文", value: $library.query, focus: library.focus,
                           submit: { _ in openResult(fromField: true) }, escape: escape,
                           move: { navigate($0, fromField: true) })
                ToolButton("清空或退出搜索", "xmark.circle.fill", action: escape)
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
                    if visible.isEmpty && !library.query.isEmpty {
                        Text(library.searching ? "正在搜索…" : "没有匹配的日记")
                            .font(.callout).foregroundStyle(ink.secondary).padding(.top, 24)
                    }
                    ForEach(visible) { entry in
                        let pinned = library.pinned.contains(entry.id)
                        LibraryRow(entry: entry, ink: ink, selected: selected == entry.id,
                                   active: selected == entry.id ? active : nil,
                                   locked: locked, pinned: pinned, generation: generation,
                                   focused: listFocused && (cursor ?? selected) == entry.id) { id in
                            cursor = id
                            listFocused = true
                            select(id)
                        }
                        .contextMenu {
                            if !locked {
                                Button(pinned ? "取消置顶" : "置顶", systemImage: pinned ? "pin.slash" : "pin") {
                                    library.toggle(entry.id)
                                }
                                if entry.current != nil {
                                    Button("复制文件路径", systemImage: "doc.on.doc") { copyPath(entry) }
                                }
                            }
                        }
                        .id(entry.id)
                    }
                }
                .padding(6)
            }
            .scrollIndicators(.hidden)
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
                    if pinned {
                        Image(systemName: "pin.fill").font(.caption2).foregroundStyle(ink.secondary)
                    }
                    if let active {
                        Image(systemName: "waveform").foregroundStyle(ink.signal)
                        Text(active)
                    } else {
                        Text(verbatim: preview?.title ?? entry.started)
                    }
                }
                .font(.system(size: 14, weight: .medium)).foregroundStyle(ink.text)
                HStack(spacing: 7) {
                    Text(entry.shortTime).monospacedDigit().fixedSize()
                    if active == nil {
                        Text(verbatim: preview?.detail ?? "").truncationMode(.tail)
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
        .allowsHitTesting(!locked).accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { hovered = $0 }
        .task(id: "\(generation):\(entry.current?.path ?? "")") {
            let value = await Task.detached(priority: .utility) { JournalPreview(entry) }.value
            if !Task.isCancelled { preview = value }
        }
    }
}

struct SidebarSplit: View {
    let ink: Ink
    let width: CGFloat
    let limit: CGFloat
    @Binding var storedWidth: Double
    @State private var initial: CGFloat?
    @State private var hover = false

    var body: some View {
        Rectangle().fill(hover ? ink.secondary.opacity(0.55) : ink.line)
            .frame(width: 1).frame(width: 8)
            .contentShape(Rectangle())
            .onHover { inside in
                guard inside != hover else { return }
                hover = inside
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .onDisappear { if hover { NSCursor.pop() } }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { event in
                    if initial == nil { initial = width }
                    storedWidth = min(limit, max(194, (initial ?? width) + event.translation.width))
                }
                .onEnded { _ in initial = nil })
            .onTapGesture(count: 2) { storedWidth = 256 }
            .help("拖动调整侧栏，双击恢复默认宽度")
    }
}
