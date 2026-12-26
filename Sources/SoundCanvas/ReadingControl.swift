import SwiftUI

/// Compact native fallback if the bundled toolbar is unavailable.
struct NativeReadingControl: View {
    @ObservedObject var preferences: ReadingPreferences

    var body: some View {
        ScrollView { nativeControls }
            .controlSize(.small).frame(height: 282)
    }

    private func binding<T>(_ key: WritableKeyPath<ReadingStyle, T>) -> Binding<T> {
        Binding(get: { preferences.style[keyPath: key] },
                set: { value in preferences.change { $0[keyPath: key] = value } })
    }

    private var nativeControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button("恢复默认", action: preferences.reset)
            Picker("正文宽度", selection: binding(\.width)) {
                Text("窄").tag(ReadingStyle.Width.narrow)
                Text("标准").tag(ReadingStyle.Width.normal)
                Text("宽").tag(ReadingStyle.Width.wide)
                Text("全宽").tag(ReadingStyle.Width.full)
                Text("自定义").tag(ReadingStyle.Width.custom)
            }
            if preferences.style.width == .custom {
                Stepper("自定义宽度  \(preferences.style.customWidth) pt", value: binding(\.customWidth),
                        in: 480...3840, step: 10)
            }
            Picker("基础字体", selection: binding(\.family)) {
                Text("无衬线").tag(ReadingStyle.Family.sans)
                Text("衬线").tag(ReadingStyle.Family.serif)
                Text("等宽").tag(ReadingStyle.Family.monospace)
            }
            Picker("中文字体", selection: binding(\.chinese)) {
                Text("系统默认").tag("")
                ForEach(JournalFonts.chineseFamilies, id: \.name) { Text($0.label).tag($0.name) }
            }
            Stepper("字号  \(preferences.style.size) pt", value: binding(\.size), in: 12...24)
            Picker("标题字重", selection: binding(\.weight)) {
                if preferences.style.family != .monospace { Text("中等").tag(500) }
                Text("半粗").tag(600)
                Text("粗体").tag(700)
                Text("特粗").tag(800)
            }
            Stepper("行距  \(preferences.style.lineHeight, specifier: "%.1f") 倍",
                    value: binding(\.lineHeight), in: 1...2.5, step: 0.1)
            Picker("文字方向", selection: binding(\.direction)) {
                Text("自动").tag(ReadingStyle.Direction.auto)
                Text("从左到右").tag(ReadingStyle.Direction.ltr)
                Text("从右到左").tag(ReadingStyle.Direction.rtl)
            }
            Stepper("正文缩放  \(preferences.style.zoom)%", value: binding(\.zoom), in: 70...150, step: 5)
        }
    }
}

struct WidthHandles: View {
    @ObservedObject var preferences: ReadingPreferences
    let ink: Ink
    @State private var initial: CGFloat?
    @State private var hovered: CGFloat?

    var body: some View {
        GeometryReader { bounds in
            ForEach([CGFloat(-1), 1], id: \.self) { side in
                Capsule().fill(ink.secondary.opacity(hovered == side || initial != nil ? 0.7 : 0.18))
                    .frame(width: 3, height: 36)
                    .frame(width: 18, height: 90).contentShape(Rectangle())
                    .onHover { inside in
                        hovered = inside ? side : nil
                        if inside { NSCursor.resizeLeftRight.set() } else { NSCursor.arrow.set() }
                    }
                    .onTapGesture(count: 2) { preferences.change { $0.width = .normal } }
                    .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                        .onChanged { drag in
                            let start = initial ?? bounds.size.width
                            initial = start
                            preferences.change { $0.resize(to: start + side * drag.translation.width * 2) }
                        }.onEnded { _ in initial = nil })
                    .help("拖动调整正文宽度，双击恢复标准")
                    .position(x: side < 0 ? -15 : bounds.size.width + 15, y: bounds.size.height / 2)
            }
        }
    }
}
