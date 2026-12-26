import SwiftUI

/// Both live and recorded audio supply normalized levels. Renderers have no transport state.
enum WaveformStyle: String, CaseIterable {
    case bars = "柱状波形"
    case trace = "脉冲曲线"

    func path(levels: [CGFloat], size: CGSize, live: Bool) -> Path {
        var path = Path()
        guard !levels.isEmpty, size.width > 0, size.height > 4 else { return path }
        let count = min(levels.count, max(1, Int(size.width / (self == .bars ? 4 : 2.5))))
        let stride = size.width / CGFloat(count)
        let baseline = size.height / 2
        var previous: CGFloat = 0
        if self == .trace { path.move(to: CGPoint(x: 0, y: baseline)) }
        for i in 0..<count {
            let start = i * levels.count / count
            let end = (i + 1) * levels.count / count
            let samples = levels[start..<end]
            let level = live ? samples.max() ?? 0 : samples.reduce(0, +) / CGFloat(samples.count)
            let x = (CGFloat(i) + 0.5) * stride
            let normalized = min(1, max(0, level))
            let amplitude = normalized * normalized
            switch self {
            case .bars:
                let height = max(0.2, amplitude * (size.height / 2 - 2))
                path.move(to: CGPoint(x: x, y: size.height / 2 - height))
                path.addLine(to: CGPoint(x: x, y: size.height / 2 + height))
            case .trace:
                // Plot changes in energy around zero. Rising and falling edges
                // point in opposite directions, steady audio stays on the baseline.
                let delta = amplitude - previous
                let offset = sqrt(abs(delta)) * (baseline - 2)
                path.addLine(to: CGPoint(x: x, y: baseline + (delta < 0 ? offset : -offset)))
                previous = amplitude
            }
        }
        if self == .trace { path.addLine(to: CGPoint(x: size.width, y: baseline)) }
        return path
    }
}

struct Waveform: View {
    @AppStorage("waveformStyle") private var style = WaveformStyle.bars
    let levels: [CGFloat]
    let tint: Color
    var progress: CGFloat?
    var remaining: Color = .secondary

    var body: some View {
        Canvas { context, size in
            let path = style.path(levels: levels, size: size, live: progress == nil)
            let stroke = StrokeStyle(lineWidth: style == .bars ? 2.3 : 1.6, lineCap: .round, lineJoin: .round)
            if let progress {
                let x = min(1, max(0, progress)) * size.width
                context.stroke(path, with: .color(remaining), style: stroke)
                var played = context
                played.clip(to: Path(CGRect(x: 0, y: 0, width: x, height: size.height)))
                played.stroke(path, with: .color(tint), style: stroke)
                context.fill(Path(roundedRect: CGRect(x: max(0, x - 1), y: 0, width: 2, height: size.height),
                                  cornerRadius: 1), with: .color(tint))
            } else {
                context.stroke(path, with: .color(tint), style: stroke)
            }
        }
        .contentShape(Rectangle())
        .help("右键切换声波样式")
        .contextMenu {
            Picker("声波样式", selection: $style) {
                ForEach(WaveformStyle.allCases, id: \.self) { Text($0.rawValue) }
            }.pickerStyle(.inline)
        }
    }
}
