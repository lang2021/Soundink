import UniformTypeIdentifiers
import SwiftUI
import WebKit

enum InterfaceLanguage: String, Codable {
    case zh, en
    static var current: Self { Self(rawValue: UserDefaults.standard.string(forKey: "interfaceLanguage") ?? "") ?? .zh }

    func date(_ value: String) -> String {
        guard self == .en, value.contains("月") else { return value }
        let parts = value.split(separator: " ")
        guard let first = parts.first else { return value }
        let numbers = first.split(whereSeparator: { !$0.isNumber })
        guard numbers.count >= 2, let month = Int(numbers[numbers.count - 2]), (1...12).contains(month),
              let day = numbers.last else { return value }
        let name = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][month - 1]
        let year = numbers.count == 3 ? ", " + numbers[0] : ""
        let week = ["星期一":"Mon", "星期二":"Tue", "星期三":"Wed", "星期四":"Thu",
                    "星期五":"Fri", "星期六":"Sat", "星期日":"Sun"]
        let rest = parts.dropFirst().map { week[String($0)] ?? String($0) }.joined(separator: " ")
        return name + " " + day + year + " " + rest
    }

    func callAsFunction(_ chinese: String, _ english: String) -> String { self == .en ? english : chinese }
}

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
    var foldersEnabled = true
    var noteSort: NoteSort = .modified
    var noteDirection: NoteDirection = .descending
    var git = VersionControlState()
    var canSwitch = true
    var language: InterfaceLanguage = .zh
    var cli = false
    var cliPath = ""
    var notice = ""
    var dictionary = PersonalDictionary()
    var refinerReady = LocalProof.ready
    var version = SettingsState.appVersion()

    static func appVersion(_ bundle: Bundle = .main) -> String {
        guard let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else {
            return "—"
        }
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return "V" + version + (build.map { " (\($0))" } ?? "")
    }
}

enum Integrations {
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
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    @State private var cli = Integrations.installedCLI
    @State private var template = NoteFolder.template
    @ObservedObject var recorder: Recorder
    @ObservedObject var versions: FolderVersionModel
    @ObservedObject var library: LibrarySearch
    let initialTab: Int
    let ink: Ink
    let back: () -> Void

    var body: some View {
        let state = SettingsState(engine: choice.rawValue, dark: ink.dark, theme: theme.rawValue,
                                  waveform: waveform.rawValue, scratch: scratch,
                                  size: reading.style.size, letterSpacing: reading.style.letterSpacing,
                                  style: reading.style, colors: reading.colors, fonts: JournalFonts.chineseFamilies,
                                  initialTab: initialTab, template: template, foldersEnabled: library.foldersEnabled,
                                  noteSort: library.noteSort, noteDirection: library.noteDirection,
                                  git: versions.info.root == FolderVersions.canonical(Entry.root).path ? versions.info : VersionControlState(),
                                  canSwitch: recorder.state == .idle && NoteFolder.override == nil,
                                  language: ui, cli: cli, cliPath: Integrations.cliURL.path, notice: recorder.dictionaryError ?? notice,
                                  dictionary: recorder.dictionary)
        ZStack(alignment: .top) {
            if failed {
                VStack(alignment: .leading, spacing: 24) {
                    Button(ui("返回笔记", "Back to notes"), systemImage: "arrow.left", action: back)
                    HStack {
                        Text(ui("设置", "Settings")).font(.title2)
                        Text(state.version).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(ui("设置页面加载失败，已切换到简易设置。", "Settings failed to load. Showing basic settings."))
                        .font(.callout)
                    Button(ui("复制版本信息", "Copy version")) { handle(.copyVersion) }
                    Picker(ui("转录模型", "Transcription model"), selection: $choice) {
                        ForEach(SubtitleEngine.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    Picker(ui("主题", "Theme"), selection: $theme) {
                        ForEach(PaperTheme.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    Picker(ui("声波样式", "Waveform"), selection: $waveform) {
                        ForEach(WaveformStyle.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    Stepper("正文字号  \(reading.style.size) pt",
                            value: Binding(get: { reading.style.size }, set: reading.setSize), in: 12...24)
                    Stepper("字间距  \(reading.style.letterSpacing.formatted()) pt",
                            value: Binding(get: { reading.style.letterSpacing }, set: reading.setLetterSpacing),
                            in: -1...4, step: 0.5)
                    Picker(ui("界面语言", "Language"), selection: $ui) {
                        Text("简体中文").tag(InterfaceLanguage.zh)
                        Text("English").tag(InterfaceLanguage.en)
                    }
                    Toggle(ui("使用侧栏", "Use sidebar"), isOn: $scratch)
                    Toggle(ui("显示文件夹树", "Show folder tree"), isOn: $library.foldersEnabled)
                    Picker(ui("笔记排序", "Sort notes by"), selection: $library.noteSort) {
                        Text(ui("修改时间", "Date modified")).tag(NoteSort.modified)
                        Text(ui("创建时间", "Date created")).tag(NoteSort.created)
                        Text(ui("文件名", "Filename")).tag(NoteSort.filename)
                    }
                    Picker(ui("排序方向", "Order"), selection: $library.noteDirection) {
                        Text(ui("升序", "Ascending")).tag(NoteDirection.ascending)
                        Text(ui("降序", "Descending")).tag(NoteDirection.descending)
                    }
                    Toggle(ui("版本控制", "Version control"), isOn: Binding(get: { versions.info.enabled }, set: versions.enable))
                    if versions.info.enabled && !versions.info.initialized {
                        Button(ui("初始化本地版本", "Initialize local versions")) { versions.initialize() }.disabled(versions.info.busy)
                    }
                    Text(versions.info.error).font(.caption).foregroundStyle(.orange)
                    Button(ui("打开文件夹", "Open folder")) { handle(.folder) }
                    Button(ui("更换文件夹", "Change folder")) { handle(.chooseFolder) }.disabled(!state.canSwitch)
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
            cli = Integrations.installedCLI
        }
    }

    private func switchTo(_ folder: URL, ignoring ignored: [String]) {
        do {
            try recorder.switchFolder(to: folder, ignoring: ignored)
            notice = ""
        } catch { notice = error.localizedDescription }
    }

    private func glossary(_ command: String, id: UUID?) throws {
        switch command {
        case "new": recorder.termEditor = PersonalTerm()
        case "edit": recorder.termEditor = recorder.dictionary.words.first { $0.id == id }
        case "learn":
            guard let edit = recorder.dictionary.history.first(where: { $0.id == id }) else { return }
            recorder.termEditor = edit.draft
        case "import":
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.json]
            guard panel.runModal() == .OK, let url = panel.url else { return }
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            guard data.count <= 2_000_000 else { throw Failure(ui("词表过大。", "Glossary too large.")) }
            let incoming = try JSONDecoder().decode([PersonalTerm].self, from: data)
            try recorder.updateDictionary { dictionary in
                for var term in incoming.reversed() {
                    if dictionary.words.contains(where: {
                        $0.term == term.term && $0.aliases == term.aliases && $0.context == term.context &&
                        $0.avoid == term.avoid && $0.enabled == term.enabled
                    }) { continue }
                    term.id = UUID()
                    try dictionary.put(term)
                }
            }
            notice = ui("词表已导入。", "Glossary imported.")
        case "export":
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "Soundink-Glossary.json"
            panel.allowedContentTypes = [.json]
            guard panel.runModal() == .OK, let url = panel.url else { return }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(recorder.dictionary.words).write(to: url, options: .atomic)
        default:
            try recorder.updateDictionary { dict in
                switch command {
                case "auto": dict.automatic.toggle()
                case "remember": dict.remember.toggle()
                case "clear": dict.history.removeAll()
                case "forget": dict.history.removeAll { $0.id == id }
                case "delete": dict.words.removeAll { $0.id == id }
                case "toggle":
                    if let i = dict.words.firstIndex(where: { $0.id == id }) { dict.words[i].enabled.toggle() }
                default: break
                }
            }
        }
    }

    private func handle(_ action: SettingsWeb.Action) {
        guard recorder.quitPhase == .none else { return }
        switch action {
        case .glossary(let command, let id):
            do {
                notice = ""
                try glossary(command, id: id)
            } catch { notice = error.localizedDescription }
        case .gitEnabled(let enabled):
            guard versions.info.root == FolderVersions.canonical(Entry.root).path else { return }
            versions.enable(enabled)
        case .gitInitialize:
            guard versions.info.root == FolderVersions.canonical(Entry.root).path else { return }
            versions.initialize()
        case .back: back()
        case .folder:
            do {
                let folder = try NoteFolder.available(Entry.root)
                if !NSWorkspace.shared.open(folder) { throw Failure("无法打开文件夹。") }
                notice = ""
            } catch { notice = error.localizedDescription }
        case .chooseFolder:
            guard recorder.state == .idle, NoteFolder.override == nil else { return }
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.directoryURL = Entry.root
            panel.prompt = ui("选择文件夹", "Choose folder")
            panel.message = ui("显示这里的笔记，并将新录音保存在这里。原有文件不会移动。", "Open notes here and save new recordings here. Existing files stay in place.")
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
        case .copyVersion:
            let version = "Soundink " + SettingsState.appVersion()
            notice = JournalOutput.copy(version) ? ui("已复制版本信息", "Version copied") : ui("复制失败", "Copy failed")
        case .copyCLI: notice = JournalOutput.copy(Integrations.cliURL.path) ? ui("已复制命令路径", "Command path copied") : ui("复制失败", "Copy failed")
        case .toggleCLI:
            do {
                try Integrations.setCLI(!cli)
                cli = Integrations.installedCLI
                notice = cli ? ui("命令行工具已安装", "Command line tool installed") : ui("已移除命令行快捷方式", "Command line shortcut removed")
            } catch { notice = error.localizedDescription }
        case .licenses:
            if let url = Bundle.main.url(forResource: "Sidebar-Licenses", withExtension: "txt"),
               NSWorkspace.shared.open(url) {
                notice = ""
            } else {
                notice = ui("无法打开开源许可文件。", "Could not open the license file.")
            }
        case .engine(let value): choice = value
        case .theme(let value): theme = value
        case .waveform(let value): waveform = value
        case .language(let value): ui = value
        case .scratch(let value): scratch = value
        case .noteSort(let value): library.noteSort = value
        case .noteDirection(let value): library.noteDirection = value
        case .foldersEnabled(let value): library.foldersEnabled = value
        case .size(let size): reading.setSize(size)
        case .letterSpacing(let spacing): reading.setLetterSpacing(spacing)
        }
    }
}

struct SettingsWeb: NSViewRepresentable {
    enum Action: Equatable {
        case back, folder, engine(SubtitleEngine), theme(PaperTheme), scratch(Bool)
        case gitEnabled(Bool), gitInitialize
        case language(InterfaceLanguage)
        case size(Int), letterSpacing(Double), waveform(WaveformStyle)
        case foldersEnabled(Bool)
        case noteSort(NoteSort), noteDirection(NoteDirection)
        case chooseFolder, defaultFolder, template(String), ignore(String, Bool), resetIgnored
        case reading(String, String), color(String, String, String)
        case copyVersion, copyCLI, toggleCLI, licenses
        case glossary(String, UUID?)
    }

    var resource = Bundle.main.url(forResource: "Sidebar", withExtension: "html")
    let state: SettingsState
    let perform: (Action) -> Void
    let fallback: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        context.coordinator.makeView(resource: resource, name: "settings", label: state.language("设置", "Settings"))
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
            case "gitEnabled", "gitInitialize":
                guard body["root"] as? String == parent.state.git.root, !parent.state.git.busy else { return }
                if body["action"] as? String == "gitInitialize" {
                    guard parent.state.git.enabled else { return }; parent.perform(.gitInitialize)
                } else if let enabled = body["value"] as? Bool { parent.perform(.gitEnabled(enabled)) }
            case "glossary": parent.perform(.glossary(value, UUID(uuidString: body["id"] as? String ?? "")))
            case "engine":
                if let engine = SubtitleEngine(rawValue: value) { parent.perform(.engine(engine)) }
            case "theme":
                if let theme = PaperTheme(rawValue: value) { parent.perform(.theme(theme)) }
            case "waveform":
                if let style = WaveformStyle(rawValue: value) { parent.perform(.waveform(style)) }
            case "language":
                if let language = InterfaceLanguage(rawValue: value) { parent.perform(.language(language)) }
            case "scratch":
                if let scratch = body["value"] as? Bool { parent.perform(.scratch(scratch)) }
            case "size":
                if let n = body["value"] as? Int, (12...24).contains(n) { parent.perform(.size(n)) }
            case "letterSpacing":
                if let n = body["value"] as? Double, (-1...4).contains(n), (n * 2).rounded() == n * 2 {
                    parent.perform(.letterSpacing(n))
                }
            case "noteSort":
                if let sort = NoteSort(rawValue: value) { parent.perform(.noteSort(sort)) }
            case "noteDirection":
                if let direction = NoteDirection(rawValue: value) { parent.perform(.noteDirection(direction)) }
            case "foldersEnabled":
                if let enabled = body["value"] as? Bool { parent.perform(.foldersEnabled(enabled)) }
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
            case "copyVersion": parent.perform(.copyVersion)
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
