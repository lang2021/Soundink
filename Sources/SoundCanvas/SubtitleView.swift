import SwiftUI

struct ReadingPosition {
    private(set) var following = true
    private(set) var atBottom = true

    mutating func scrollBegan() { following = false }
    mutating func moved(toBottom: Bool) {
        // A new caption can arrive during elastic scrolling, before .idle.
        // Resume as soon as a reader coming from above reaches the end.
        if !atBottom && toBottom { following = true }
        atBottom = toBottom
    }
    mutating func scrollEnded(atBottom: Bool) {
        self.atBottom = atBottom
        following = atBottom
    }
}

struct SubtitleView: View {
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    let captions: Captions
    let placeholder: String
    let maxWidth: CGFloat
    @State private var reading = ReadingPosition()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func atBottom(_ geometry: ScrollGeometry) -> Bool {
        geometry.contentSize.height - geometry.visibleRect.maxY <= 24
    }

    var body: some View {
        GeometryReader { viewport in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 15) {
                        if captions.isEmpty && !placeholder.isEmpty {
                            Text(placeholder).foregroundStyle(.secondary)
                        }
                        ForEach(captions.paragraphs.indices, id: \.self) { i in
                            Text(captions.paragraphs[i])
                        }
                        if !captions.stable.isEmpty || !captions.draft.isEmpty {
                            Text(current)
                        }
                        Color.clear.frame(height: max(22, viewport.size.height * 0.29)).id("live")
                    }
                    .font(.system(size: min(maxWidth, viewport.size.width - 2 * ReadingStyle.gutter) < 520 ? 21 : 24))
                    .lineSpacing(8)
                    .textSelection(.enabled)
                    .frame(maxWidth: maxWidth, alignment: .leading)
                    .padding(.horizontal, ReadingStyle.gutter)
                    .frame(maxWidth: .infinity)
                    .slimScrollContent()
                }
                .onScrollGeometryChange(for: Bool.self, of: atBottom) { _, value in
                    reading.moved(toBottom: value)
                }
                .onScrollPhaseChange { old, phase, context in
                    if phase == .interacting || phase == .tracking {
                        reading.scrollBegan()
                    } else if phase == .idle && old != .idle && old != .animating {
                        reading.scrollEnded(atBottom: atBottom(context.geometry))
                    }
                }
                .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentSize.height }) { _, _ in
                    if reading.following { proxy.scrollTo("live", anchor: .bottom) }
                }
                .overlay(alignment: .bottom) {
                    if !reading.following && !reading.atBottom {
                        Button(ui("回到实时", "Back to live"), systemImage: "arrow.down.to.line") {
                            reading.scrollEnded(atBottom: true)
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                                proxy.scrollTo("live", anchor: .bottom)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                        .tint(Color(red: 0.39, green: 0.94, blue: 0.81))
                        .foregroundStyle(.black)
                        .padding(.bottom, 8)
                    }
                }
            }
        }
    }

    private var current: AttributedString {
        var tail = AttributedString(captions.draft)
        tail.foregroundColor = .secondary
        return AttributedString(captions.stable) + tail
    }
}
