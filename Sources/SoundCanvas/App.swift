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
                Button("设置…") { recorder.actions.send(.settings) }
                    .keyboardShortcut(",").disabled(!recorder.canBrowse)
            }
            CommandMenu("笔记") {
                Button("新建录音") { recorder.actions.send(.newRecording) }
                    .keyboardShortcut("n").disabled(recorder.state != .idle)
                Button("切换最近打开") { recorder.actions.send(.recent) }
                    .keyboardShortcut("o", modifiers: [.command, .shift]).disabled(!recorder.canBrowse)
                Button("快捷键") { recorder.actions.send(.shortcuts) }
                    .keyboardShortcut("/").disabled(!recorder.canBrowse)
                Button("放大界面") { recorder.actions.send(.zoom(5)) }.keyboardShortcut("=")
                Button("缩小界面") { recorder.actions.send(.zoom(-5)) }.keyboardShortcut("-")
                Button("还原缩放") { recorder.actions.send(.zoom(0)) }.keyboardShortcut("0")
                Divider()
                Button("搜索全部笔记") { recorder.actions.send(.library) }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                    .disabled(!recorder.canBrowse)
                Group {
                    Button("重新载入") { recorder.actions.send(.reload) }.keyboardShortcut("r")
                    Button("粗体") { recorder.actions.send(.format(.bold)) }.keyboardShortcut("b")
                    Button("斜体") { recorder.actions.send(.format(.italic)) }.keyboardShortcut("i")
                    Button("插入链接") { recorder.actions.send(.format(.link)) }.keyboardShortcut("k")
                    Button("保存笔记") { recorder.actions.send(.save) }
                        .keyboardShortcut("s")
                    Divider()
                    Button("篇内查找") { recorder.actions.send(.find) }
                        .keyboardShortcut("f")
                    Button("查找与替换") { recorder.actions.send(.replace) }
                        .keyboardShortcut("f", modifiers: [.option, .command])
                    Divider()
                    Button("切换 Markdown 源码") { recorder.actions.send(.source) }
                        .keyboardShortcut("m", modifiers: [.command, .shift])
                    Button("复制纯文本") { recorder.actions.send(.plain) }
                        .keyboardShortcut("c", modifiers: [.command, .shift])
                    Button("导出 Markdown…") { recorder.actions.send(.export) }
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
