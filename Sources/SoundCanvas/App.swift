import SwiftUI

@main
enum Launcher {

    @MainActor static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.isEmpty || args.first?.hasPrefix("-psn_") == true {
            SoundCanvas.main()
        } else {
            do { try Command.execute(args) }
            catch {
                FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
                exit(1)
            }
        }
    }

}

struct SoundCanvas: App {
    @AppStorage("useTipTap") private var useTipTap = true
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    @StateObject private var recorder = Recorder()
    @State private var windowPinned = false
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.openWindow) private var openWindow

    private func performEditingCommand(_ action: String) {
        if recorder.find.rich?.performEditingCommand(action) == true { return }
        NSApp.sendAction(NSSelectorFromString(action + ":"), to: nil, from: nil)
    }

    var body: some Scene {
        // Finder can launch the app without first constructing its normal window.
        delegate.openWindow = openWindow
        return Window("Soundink", id: "diary") {
            DiaryView(recorder: recorder, windowPinned: $windowPinned)
                .frame(minWidth: 760, minHeight: 550)
                .background(CloseGuard(recorder: recorder))
                .onAppear { delegate.attach(recorder) }
        }
        .defaultLaunchBehavior(.presented)
        .windowLevel(windowPinned ? .floating : .normal)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 930, height: 660)
        .commands {
            CommandGroup(replacing: .undoRedo) {
                Button(ui("撤销", "Undo")) { performEditingCommand("undo") }.keyboardShortcut("z")
                Button(ui("重做", "Redo")) { performEditingCommand("redo") }.keyboardShortcut("z", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .pasteboard) {
                Button(ui("剪切", "Cut")) { performEditingCommand("cut") }.keyboardShortcut("x")
                Button(ui("复制", "Copy")) { performEditingCommand("copy") }.keyboardShortcut("c")
                Button(ui("粘贴", "Paste")) { performEditingCommand("paste") }.keyboardShortcut("v")
                Button(ui("删除", "Delete")) { NSApp.sendAction(NSSelectorFromString("delete:"), to: nil, from: nil) }
                Divider()
                Button(ui("全选", "Select All")) { performEditingCommand("selectAll") }
                    .keyboardShortcut("a")
            }
            CommandGroup(replacing: .appSettings) {
                Button(ui("设置…", "Settings…")) { recorder.actions.send(.settings) }
                    .keyboardShortcut(",").disabled(!recorder.canBrowse)
            }
            CommandMenu(ui("笔记", "Notes")) {
                Button(ui("新建笔记", "New Note")) { recorder.actions.send(.newNote) }
                    .keyboardShortcut("n").disabled(!recorder.canBrowse)
                Button(ui("新建录音", "New Recording")) { recorder.actions.send(.newRecording) }
                    .keyboardShortcut("n", modifiers: [.command, .shift]).disabled(recorder.state != .idle)
                Button(ui("切换最近打开", "Toggle Recent")) { recorder.actions.send(.recent) }
                    .keyboardShortcut("o", modifiers: [.command, .shift]).disabled(!recorder.canBrowse)
                Button(ui("快捷键", "Shortcuts")) { recorder.actions.send(.shortcuts) }
                    .keyboardShortcut("/").disabled(!recorder.canBrowse)
                Button(ui("放大界面", "Zoom in")) { recorder.actions.send(.zoom(5)) }.keyboardShortcut("=")
                Button(ui("缩小界面", "Zoom out")) { recorder.actions.send(.zoom(-5)) }.keyboardShortcut("-")
                Button(ui("还原缩放", "Reset zoom")) { recorder.actions.send(.zoom(0)) }.keyboardShortcut("0")
                Divider()
                Button(ui("搜索全部笔记", "Search notes")) { recorder.actions.send(.library) }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                    .disabled(!recorder.canBrowse)
                Button(ui("切换专注模式", "Toggle Focus Mode")) { recorder.actions.send(.focus) }
                    .keyboardShortcut(.return, modifiers: [.command, .shift])
                Group {
                    Button(ui("重新载入", "Reload")) { recorder.actions.send(.reload) }.keyboardShortcut("r")
                    Button(ui("粗体", "Bold")) { recorder.actions.send(.format(.bold)) }.keyboardShortcut("b")
                    Button(ui("斜体", "Italic")) { recorder.actions.send(.format(.italic)) }.keyboardShortcut("i")
                    Button(ui("插入链接", "Insert link")) { recorder.actions.send(.format(.link)) }.keyboardShortcut("k")
                    Button(ui("保存笔记", "Save Note")) { recorder.actions.send(.save) }
                        .keyboardShortcut("s")
                    Divider()
                    Button(ui("篇内查找", "Find in note")) { recorder.actions.send(.find) }
                        .keyboardShortcut("f")
                    Button(ui("查找与替换", "Find and replace")) { recorder.actions.send(.replace) }
                        .keyboardShortcut("f", modifiers: [.option, .command])
                    Divider()
                    Button(ui("命令面板", "Command Palette")) { recorder.actions.send(.palette) }
                        .keyboardShortcut("p")
                    Button(ui("打印…", "Print…")) { recorder.actions.send(.printNote) }
                        .keyboardShortcut("p", modifiers: [.command, .shift])
                    Button(ui("复制 HTML", "Copy HTML")) { recorder.actions.send(.html) }
                    Button(ui("切换 Markdown 源码", "Toggle Markdown source")) { recorder.actions.send(.source) }
                        .keyboardShortcut("m", modifiers: [.command, .shift])
                    Button(useTipTap ? ui("切换到原生编辑器", "Use Native Editor") : ui("切换到结构化编辑器", "Use Structured Editor")) {
                        if recorder.saveEdits() {
                            recorder.find.close(restore: false)
                            useTipTap.toggle()
                        }
                    }
                    Button(ui("复制纯文本", "Copy plain text")) { recorder.actions.send(.plain) }
                        .keyboardShortcut("c", modifiers: [.command, .shift])
                    Button(ui("导出 Markdown…", "Export Markdown…")) { recorder.actions.send(.export) }
                }.disabled(!recorder.canBrowse || recorder.pageState != .idle)
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) weak var recorder: Recorder?
    var openWindow: OpenWindowAction?
    private var waiting: [URL] = []

    func attach(_ recorder: Recorder) {
        self.recorder = recorder
        if !waiting.isEmpty {
            DispatchQueue.main.async { [weak self] in self?.presentFiles() }
        }
    }

    // The default SwiftUI open-document route closes this single Window before
    // forwarding the files. Receive Finder's event before that teardown instead.
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(openDocuments(_:reply:)),
                                                    forEventClass: kCoreEventClass, andEventID: kAEOpenDocuments)
    }

    @objc private func openDocuments(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let list = event.paramDescriptor(forKeyword: keyDirectObject) else { return }
        let urls = (0..<list.numberOfItems).compactMap { list.atIndex($0 + 1)?.fileURLValue }
        application(NSApp, open: urls)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        waiting.append(contentsOf: urls)
        // Finish launch before asking SwiftUI to present its existing scene.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.openWindow?(id: "diary")
            self.presentFiles()
        }
    }

    private func presentFiles() {
        guard let recorder, !waiting.isEmpty else { return }
        if NSApp.isHidden { NSApp.unhide(nil) }
        if let window = recorder.mainWindow ?? NSApp.mainWindow {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
        }
        NSApp.activate()
        recorder.pendingURLs.append(contentsOf: waiting)
        waiting.removeAll()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { waiting.isEmpty }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let recorder, recorder.quitPhase != .approved else { return .terminateNow }
        if recorder.recordingEntry != nil {
            sender.windows.first { $0.title == "Soundink" }?.makeKeyAndOrderFront(nil)
        }
        recorder.requestQuit()
        return .terminateCancel
    }
}
