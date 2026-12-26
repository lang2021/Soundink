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
    var style = ReadingStyle()
    var colors: [String: String] = [:]
    var fonts: [JournalFonts.Choice] = []
    var initialTab = 0
    var folder = (Entry.root.path as NSString).abbreviatingWithTildeInPath
    var template = NoteFolder.template
    var counter = NoteFolder.nextCounter(in: Entry.root)
    var ignored = NoteFolder.ignored
    var canSwitch = true
    var providers: [String] = []
    var cli = false
    var cliPath = ""
    var notice = ""
}

enum Integrations {
    static let urls = [
        "claude": "https://code.claude.com/docs/en/quickstart",
        "codex": "https://github.com/openai/codex",
        "opencode": "https://opencode.ai",
        "ollama": "https://ollama.com",
        "scratch": "https://github.com/erictli/scratch"
    ]
    static var installed: [String] {
        let search = (ProcessInfo.processInfo.environment["PATH"] ?? "").components(separatedBy: ":")
        let dirs = [".local/bin", ".local/node/bin", ".opencode/bin", ".npm-global/bin", ".bun/bin"]
            .map { Entry.home.appending(path: $0).path } + ["/opt/homebrew/bin", "/usr/local/bin"] + search
        return ["claude", "codex", "opencode", "ollama"].filter { name in
            if name == "codex", let path = ProcessInfo.processInfo.environment["SOUNDCANVAS_CODEX"] {
                return Entry.files.isExecutableFile(atPath: path)
            }
            return dirs.contains { $0.hasPrefix("/") && Entry.files.isExecutableFile(atPath: $0 + "/" + name) }
        }
    }

    static let cliURL = Entry.home.appending(path: ".local/bin/soundcanvas")
    static var installedCLI: Bool {
        guard let executable = Bundle.main.executableURL else { return false }
        return cliURL.resolvingSymlinksInPath().path == executable.resolvingSymlinksInPath().path &&
            (try? Entry.files.destinationOfSymbolicLink(atPath: cliURL.path)) != nil
    }

    static func setCLI(_ enabled: Bool) throws {
        guard let executable = Bundle.main.executableURL else { throw Failure("找不到应用程序。") }
        if enabled {
            try Entry.files.createDirectory(at: cliURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Entry.files.createSymbolicLink(at: cliURL, withDestinationURL: executable)
        } else if installedCLI {
            try Entry.files.removeItem(at: cliURL)
        }
    }
}

struct SettingsPage: View {
    @Binding var choice: SubtitleEngine
    @Binding var theme: PaperTheme
    @ObservedObject var reading: ReadingPreferences
    @AppStorage("waveformStyle") private var waveform = WaveformStyle.bars
    @AppStorage("scratchSidebar") private var scratch = true
    @State private var failed = false
    @State private var notice = ""
    @State private var providers = Integrations.installed
    @State private var cli = Integrations.installedCLI
    @State private var template = NoteFolder.template
    @ObservedObject var recorder: Recorder
    let initialTab: Int
    let ink: Ink
    let back: () -> Void

    var body: some View {
        let state = SettingsState(engine: choice.rawValue, dark: ink.dark, theme: theme.rawValue,
                                  waveform: waveform.rawValue, scratch: scratch,
                                  size: reading.style.size, letterSpacing: reading.style.letterSpacing,
                                  style: reading.style, colors: reading.colors, fonts: JournalFonts.chineseFamilies,
                                  initialTab: initialTab, template: template,
                                  canSwitch: recorder.state == .idle && NoteFolder.override == nil,
                                  providers: providers, cli: cli, cliPath: Integrations.cliURL.path, notice: notice)
        ZStack(alignment: .top) {
            if failed {
                VStack(alignment: .leading, spacing: 24) {
                    Button("返回笔记", systemImage: "arrow.left", action: back)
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
                    Button("打开文件夹") { handle(.folder) }
                    Button("更换文件夹") { handle(.chooseFolder) }.disabled(!state.canSwitch)
                    Text(notice).font(.caption)
                }.frame(maxWidth: 440).padding(.top, 56)
            } else {
                SettingsWeb(state: state, perform: handle, fallback: { failed = true })
                    .id(initialTab)
            }
            Color.clear.frame(height: 44).contentShape(Rectangle()).gesture(WindowDragGesture())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(ink.paper)
        .onExitCommand(perform: back)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            providers = Integrations.installed
            cli = Integrations.installedCLI
        }
    }

    private func switchTo(_ folder: URL, ignoring ignored: [String]) {
        do {
            try recorder.switchFolder(to: folder, ignoring: ignored)
            notice = ""
        } catch { notice = error.localizedDescription }
    }

    private func handle(_ action: SettingsWeb.Action) {
        guard recorder.quitPhase == .none else { return }
        switch action {
        case .back: back()
        case .folder:
            do {
                try Entry.files.createDirectory(at: Entry.root, withIntermediateDirectories: true)
                if !NSWorkspace.shared.open(Entry.root) { throw Failure("无法打开文件夹。") }
                notice = ""
            } catch { notice = error.localizedDescription }
        case .chooseFolder:
            guard recorder.state == .idle, NoteFolder.override == nil else { return }
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.directoryURL = Entry.root
            panel.prompt = "选择文件夹"
            panel.message = "显示这里的笔记，并将新录音保存在这里。原有文件不会移动。"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            switchTo(url, ignoring: NoteFolder.ignored)
        case .defaultFolder:
            switchTo(NoteFolder.defaultLocation, ignoring: NoteFolder.ignored)
        case .template(let value):
            guard NoteFolder.override == nil else { return }
            template = value
            NoteFolder.defaults.set(value, forKey: "noteName")
            notice = ""
        case .ignore(let pattern, let add):
            var ignored = NoteFolder.ignored
            if add {
                guard !ignored.contains(pattern) else { return }
                ignored.append(pattern)
            } else { ignored.removeAll { $0 == pattern } }
            switchTo(Entry.root, ignoring: ignored)
        case .resetIgnored: switchTo(Entry.root, ignoring: NoteFolder.defaultIgnored)
        case .reading(let key, let value): reading.change(key, value: value)
        case .color(let mode, let key, let value): reading.color(mode: mode, key: key, hex: value)
        case .link(let name):
            if let path = Integrations.urls[name], let url = URL(string: path) { NSWorkspace.shared.open(url) }
        case .copyCLI: notice = JournalOutput.copy(Integrations.cliURL.path) ? "已复制命令路径" : "复制失败"
        case .toggleCLI:
            do {
                try Integrations.setCLI(!cli)
                cli = Integrations.installedCLI
                notice = cli ? "命令行工具已安装" : "已移除命令行快捷方式"
            } catch { notice = error.localizedDescription }
        case .licenses:
            if let url = Bundle.main.url(forResource: "Sidebar-Licenses", withExtension: "txt") {
                NSWorkspace.shared.open(url)
            }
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
        case chooseFolder, defaultFolder, template(String), ignore(String, Bool), resetIgnored
        case reading(String, String), color(String, String, String)
        case link(String), copyCLI, toggleCLI, licenses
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
            case "chooseFolder": parent.perform(.chooseFolder)
            case "defaultFolder": parent.perform(.defaultFolder)
            case "template":
                if let name = body["value"] as? String, name.count <= 120,
                   name.rangeOfCharacter(from: .newlines) == nil {
                    parent.perform(.template(name.trimmingCharacters(in: .whitespaces)))
                }
            case "addIgnore", "removeIgnore":
                let pattern = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !pattern.isEmpty, !pattern.contains("/"), !pattern.contains("\\"), pattern.count <= 255 {
                    parent.perform(.ignore(pattern, body["action"] as? String == "addIgnore"))
                }
            case "resetIgnored": parent.perform(.resetIgnored)
            case "reading":
                if let key = body["key"] as? String { parent.perform(.reading(key, value)) }
            case "color":
                if let key = body["key"] as? String, let mode = body["mode"] as? String {
                    parent.perform(.color(mode, key, value))
                }
            case "link":
                if Integrations.urls[value] != nil { parent.perform(.link(value)) }
            case "copyCLI": parent.perform(.copyCLI)
            case "toggleCLI": parent.perform(.toggleCLI)
            case "licenses": parent.perform(.licenses)
            case "folder": parent.perform(.folder)
            case "back": parent.perform(.back)
            default: break
            }
        }

        override func fallback() { parent.fallback() }
    }
}
