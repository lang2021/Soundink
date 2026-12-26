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
    let captions: Captions
    let placeholder: String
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
                    .font(.system(size: viewport.size.width < 520 ? 21 : 24))
                    .lineSpacing(8)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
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
                        Button("回到实时", systemImage: "arrow.down.to.line") {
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

/// The trace stays fixed above the scrolling transcript, including during pauses.
struct RecordingPanel: View {
    let levels: [CGFloat]
    let elapsed: Int
    let paused: Bool
    let finishing: Bool
    let status: String
    let ink: Ink
    let toggle: () -> Void
    let finish: () -> Void

    private var time: String {
        String(format: "%02d:%02d:%02d", elapsed / 3600, elapsed / 60 % 60, elapsed % 60)
    }

    var body: some View {
        VStack(spacing: 12) {
            Waveform(levels: levels, tint: paused || finishing ? ink.secondary.opacity(0.55) : ink.signal)
                .frame(height: 64)
                .accessibilityHidden(true)
            HStack(spacing: 9) {
                if finishing {
                    ProgressView().controlSize(.small)
                } else {
                    Circle().fill(paused ? ink.secondary : ink.signal).frame(width: 7, height: 7)
                }
                Text(time).font(.system(size: 14, weight: .medium).monospacedDigit()).fixedSize()
                Text(status).font(.system(size: 13)).foregroundStyle(ink.secondary).lineLimit(1).help(status)
                Spacer(minLength: 4)
                if !finishing {
                    Button(action: toggle) {
                        Label(paused ? "继续" : "暂停", systemImage: paused ? "play.fill" : "pause.fill")
                    }
                    .buttonStyle(RecordingButtonStyle(ink: ink, primary: false))
                    Button(action: finish) {
                        Label("结束录音", systemImage: "stop.fill")
                    }
                    .buttonStyle(RecordingButtonStyle(ink: ink, primary: true))
                }
            }
            .frame(height: 30)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(ink.text.opacity(ink.dark ? 0.045 : 0.022), in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(ink.line))
    }
}

private struct RecordingButtonStyle: ButtonStyle {
    let ink: Ink
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium)).imageScale(.small)
            .fixedSize().padding(.horizontal, 12).frame(height: 30)
            .foregroundStyle(primary ? ink.paper : ink.text)
            .background(primary ? ink.text : ink.text.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
            .opacity(configuration.isPressed ? 0.65 : 1)
            .contentShape(Rectangle())
    }
}

private struct Waveform: View {
    let levels: [CGFloat]
    let tint: Color

    var body: some View {
        Canvas { context, size in
            guard !levels.isEmpty, size.width > 0 else { return }
            // Keep the same time span at narrow widths without dropping short peaks.
            let count = min(levels.count, max(1, Int(size.width / 4)))
            let stride = size.width / CGFloat(count)
            var bars = Path()
            for i in 0..<count {
                let start = i * levels.count / count
                let end = (i + 1) * levels.count / count
                let peak = levels[start..<end].max() ?? 0
                let x = (CGFloat(i) + 0.5) * stride
                let height = max(0.2, peak * peak * (size.height / 2 - 2))
                bars.move(to: CGPoint(x: x, y: size.height / 2 - height))
                bars.addLine(to: CGPoint(x: x, y: size.height / 2 + height))
            }
            context.stroke(bars, with: .color(tint), style: StrokeStyle(lineWidth: 2.3, lineCap: .round))
        }
    }
}
