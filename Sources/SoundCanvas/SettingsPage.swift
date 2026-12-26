import SwiftUI
import WebKit

struct SettingsState: Encodable, Equatable {
    let engine: String
    let engines = SubtitleEngine.allCases.map(\.rawValue)
    let dark: Bool
    let theme: String
    let themes = PaperTheme.allCases.map(\.rawValue)
    let waveform: String
    let waveforms = WaveformStyle.allCases.map(\.rawValue)
    let scratch: Bool
    let size: Int
    let letterSpacing: Double
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "开发版"
    let folder = (Entry.root.path as NSString).abbreviatingWithTildeInPath
}

struct SettingsPage: View {
    @Binding var choice: SubtitleEngine
    @Binding var theme: PaperTheme
    @ObservedObject var reading: ReadingPreferences
    @AppStorage("waveformStyle") private var waveform = WaveformStyle.bars
    @AppStorage("scratchSidebar") private var scratch = true
    @State private var failed = false
    let ink: Ink
    let back: () -> Void
    let openDirectory: () -> Void

    var body: some View {
        let state = SettingsState(engine: choice.rawValue, dark: ink.dark, theme: theme.rawValue,
                                  waveform: waveform.rawValue, scratch: scratch,
                                  size: reading.style.size, letterSpacing: reading.style.letterSpacing)
        ZStack(alignment: .top) {
            if failed {
                VStack(alignment: .leading, spacing: 24) {
                    Button("返回日记", systemImage: "arrow.left", action: back)
                    Text("设置").font(.title2)
                    Picker("转录模型", selection: $choice) {
                        ForEach(SubtitleEngine.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    Picker("主题", selection: $theme) {
                        ForEach(PaperTheme.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    Picker("声波样式", selection: $waveform) {
                        ForEach(WaveformStyle.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    Stepper("正文字号  \(reading.style.size) pt",
                            value: Binding(get: { reading.style.size }, set: reading.setSize), in: 12...24)
                    Stepper("字间距  \(reading.style.letterSpacing.formatted()) pt",
                            value: Binding(get: { reading.style.letterSpacing }, set: reading.setLetterSpacing),
                            in: -1...4, step: 0.5)
                    Toggle("使用 Scratch 侧栏", isOn: $scratch)
                    Button("打开日记文件夹", action: openDirectory)
                }.frame(maxWidth: 440).padding(.top, 56)
            } else {
                SettingsWeb(state: state, perform: handle, fallback: { failed = true })
            }
            Color.clear.frame(height: 44).contentShape(Rectangle()).gesture(WindowDragGesture())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(ink.paper)
        .onExitCommand(perform: back)
    }

    private func handle(_ action: SettingsWeb.Action) {
        switch action {
        case .back: back()
        case .folder: openDirectory()
        case .engine(let value): choice = value
        case .theme(let value): theme = value
        case .waveform(let value): waveform = value
        case .scratch(let value): scratch = value
        case .size(let size): reading.setSize(size)
        case .letterSpacing(let spacing): reading.setLetterSpacing(spacing)
        }
    }
}

struct SettingsWeb: NSViewRepresentable {
    enum Action: Equatable {
        case back, folder, engine(SubtitleEngine), theme(PaperTheme), scratch(Bool)
        case size(Int), letterSpacing(Double), waveform(WaveformStyle)
    }

    var resource = Bundle.main.url(forResource: "Sidebar", withExtension: "html")
    let state: SettingsState
    let perform: (Action) -> Void
    let fallback: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        context.coordinator.makeView(resource: resource, name: "settings", label: "设置")
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.render()
    }

    static func dismantleNSView(_ web: WKWebView, coordinator: Coordinator) { coordinator.detach(web) }

    @MainActor final class Coordinator: LocalWebBridge {
        var parent: SettingsWeb
        private var last: SettingsState?
        init(_ parent: SettingsWeb) { self.parent = parent }

        override func render() {
            guard ready, let web, last != parent.state else { return }
            if last == nil { web.window?.makeFirstResponder(web) }
            last = parent.state
            do {
                let payload = try JSONSerialization.jsonObject(with: JSONEncoder().encode(parent.state))
                web.callAsyncJavaScript("window.renderSettings(state)", arguments: ["state": payload],
                                        in: nil, in: .page) { [weak self] result in
                    if case .failure = result { self?.fail() }
                }
            } catch { fail() }
        }

        override func receive(_ body: [String: Any]) {
            let value = body["value"] as? String ?? ""
            switch body["action"] as? String {
            case "engine":
                if let engine = SubtitleEngine(rawValue: value) { parent.perform(.engine(engine)) }
            case "theme":
                if let theme = PaperTheme(rawValue: value) { parent.perform(.theme(theme)) }
            case "waveform":
                if let style = WaveformStyle(rawValue: value) { parent.perform(.waveform(style)) }
            case "scratch":
                if let scratch = body["value"] as? Bool { parent.perform(.scratch(scratch)) }
            case "size":
                if let n = body["value"] as? Int, (12...24).contains(n) { parent.perform(.size(n)) }
            case "letterSpacing":
                if let n = body["value"] as? Double, (-1...4).contains(n), (n * 2).rounded() == n * 2 {
                    parent.perform(.letterSpacing(n))
                }
            case "folder": parent.perform(.folder)
            case "back": parent.perform(.back)
            default: break
            }
        }

        override func fallback() { parent.fallback() }
    }
}
