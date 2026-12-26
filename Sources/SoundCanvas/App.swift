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
                    .keyboardShortcut(",").disabled(recorder.state != .idle)
            }
            CommandMenu("日记") {
                Button("保存日记") { recorder.actions.send(.save) }
                    .keyboardShortcut("s")
                Divider()
                Button("搜索全部日记") { recorder.actions.send(.library) }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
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
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var recorder: Recorder?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let recorder else { return .terminateNow }
        if recorder.readyToClose() {
            Task {
                await recorder.unloadModel()
                sender.reply(toApplicationShouldTerminate: recorder.state == .idle)
            }
            return .terminateLater
        }
        sender.windows.first { $0.title == "SoundCanvas" }?.makeKeyAndOrderFront(nil)
        return .terminateCancel
    }
}

struct Waveform: View {
    let levels: [CGFloat]
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let center = size.height / 2
            let spacing = size.width / CGFloat(levels.count)
            var path = Path()
            for (index, level) in levels.enumerated() {
                let x = (CGFloat(index) + 0.5) * spacing
                let height = 1 + level * center * 0.88
                path.move(to: CGPoint(x: x, y: center - height))
                path.addLine(to: CGPoint(x: x, y: center + height))
            }
            context.addFilter(.shadow(color: tint.opacity(0.7), radius: 6))
            context.stroke(path, with: .color(tint), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
    }
}
