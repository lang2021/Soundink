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
    let entries: [Entry]
    let selected: String?
    let active: String?
    let locked: Bool
    let ink: Ink
    @Binding var theme: PaperTheme
    let select: (String) -> Void
    let start: () -> Void
    let openDirectory: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 40)
            HStack(spacing: 6) {
                Text("日记").font(.system(size: 16, weight: .semibold))
                Text("\(entries.count)").monospacedDigit().font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ink.secondary).padding(.horizontal, 5).padding(.vertical, 2)
                    .background(ink.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
                Spacer()
                ToolButton("新建录音", "plus", action: start).disabled(locked)
            }
            .padding(.leading, 16).padding(.trailing, 10).frame(height: 40)
            ink.rule
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(entries) { entry in
                            LibraryRow(entry: entry, ink: ink, selected: selected == entry.id,
                                       active: selected == entry.id ? active : nil,
                                       locked: locked, select: select)
                                .id(entry.id)
                        }
                    }
                    .padding(6)
                }
                .scrollIndicators(.hidden)
                .onChange(of: selected) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
                .onAppear {
                    if let selected { proxy.scrollTo(selected) }
                }
            }
            ink.rule
            HStack(spacing: 6) {
                Button(action: openDirectory) {
                    Label("日记文件夹", systemImage: "folder")
                }
                .help("在访达中打开日记文件夹")
                Spacer()
                Menu {
                    Picker("外观", selection: $theme) {
                        ForEach(PaperTheme.allCases, id: \.self) { Text($0.rawValue) }
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 15))
                        .frame(width: 28, height: 28)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("外观").help("外观 · " + theme.rawValue)
            }
            .buttonStyle(.plain).foregroundStyle(ink.secondary)
            .padding(.leading, 16).padding(.trailing, 10).frame(height: 43)
        }
        .foregroundStyle(ink.text)
        .background(ink.sidebar)
    }
}

private struct LibraryRow: View {
    let entry: Entry
    let ink: Ink
    let selected: Bool
    let active: String?
    let locked: Bool
    let select: (String) -> Void
    @State private var hovered = false
    @State private var preview: JournalPreview?
    @FocusState private var focused: Bool

    var body: some View {
        Button {
            if !locked { select(entry.id) }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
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
        .buttonStyle(.plain).focused($focused).focusEffectDisabled()
        .allowsHitTesting(!locked).accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { hovered = $0 }
        .task(id: entry.current) {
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
