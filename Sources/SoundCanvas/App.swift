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
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    @StateObject private var recorder = Recorder()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("SoundCanvas", id: "diary") {
            DiaryView(recorder: recorder)
                .frame(minWidth: 760, minHeight: 550)
                .background(CloseGuard(recorder: recorder))
                .onAppear { delegate.recorder = recorder }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 930, height: 660)
        .commands {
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
                    Button(ui("切换 Markdown 源码", "Toggle Markdown source")) { recorder.actions.send(.source) }
                        .keyboardShortcut("m", modifiers: [.command, .shift])
                    Button(ui("复制纯文本", "Copy plain text")) { recorder.actions.send(.plain) }
                        .keyboardShortcut("c", modifiers: [.command, .shift])
                    Button(ui("导出 Markdown…", "Export Markdown…")) { recorder.actions.send(.export) }
                }.disabled(!recorder.canBrowse || recorder.pageState != .idle)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var recorder: Recorder?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let recorder, recorder.quitPhase != .approved else { return .terminateNow }
        if recorder.recordingEntry != nil {
            sender.windows.first { $0.title == "SoundCanvas" }?.makeKeyAndOrderFront(nil)
        }
        recorder.requestQuit()
        return .terminateCancel
    }
}
