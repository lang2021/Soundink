import SwiftUI

/// Keep SwiftUI's window delegate for all other messages. A willClose
/// notification would be too late to cancel a close after a failed write.
struct CloseGuard: NSViewRepresentable {
    let recorder: Recorder
    func makeNSView(context: Context) -> GuardView { GuardView(recorder) }
    func updateNSView(_ view: GuardView, context: Context) {}

    final class GuardView: NSView, NSWindowDelegate {
        weak var original: NSWindowDelegate?
        let recorder: Recorder

        init(_ recorder: Recorder) {
            self.recorder = recorder
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, window.delegate !== self else { return }
            original = window.delegate
            window.delegate = self
        }
        override func viewWillMove(toWindow next: NSWindow?) {
            if let window, window.delegate === self { window.delegate = original }
            super.viewWillMove(toWindow: next)
        }
        override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || original?.responds(to: selector) == true
        }
        override func forwardingTarget(for selector: Selector!) -> Any? {
            original?.responds(to: selector) == true ? original : super.forwardingTarget(for: selector)
        }
        func windowShouldClose(_ sender: NSWindow) -> Bool {
            if recorder.quitPhase == .approved { return true }
            if recorder.recordingEntry != nil || recorder.quitPhase != .none {
                // Keep the window open through confirmation and any failed transcription.
                recorder.requestQuit()
                return false
            }
            return recorder.readyToClose() && (original?.windowShouldClose?(sender) ?? true)
        }
    }
}

/// In-window confirmation shares the journal palette and the recording controls.
struct QuitRecordingPrompt: View {
    @ObservedObject var recorder: Recorder
    let entry: Entry
    let ink: Ink

    var body: some View {
        ZStack {
            Color.black.opacity(ink.dark ? 0.32 : 0.12).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "waveform")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(ink.signal)
                    Text("结束录音并退出？").font(.system(size: 17, weight: .semibold))
                }
                HStack(spacing: 7) {
                    Text(entry.shortTime)
                    Text("·")
                    Text(recorder.state == .paused ? "已暂停" : "录音中")
                    Text(RecordingPlayback.time(Double(recorder.elapsed), hours: recorder.elapsed >= 3600))
                        .monospacedDigit()
                }
                .font(.system(size: 12)).foregroundStyle(ink.secondary)
                .padding(.top, 9)
                Text("录音和文字稿会保存在这台 Mac 上。\n退出后，无法再接着录这一段。")
                    .font(.system(size: 14)).lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 16)
                HStack(spacing: 9) {
                    Spacer()
                    Button("取消", action: recorder.cancelQuit)
                        .buttonStyle(RecordingButtonStyle(ink: ink, primary: false))
                        .keyboardShortcut(.cancelAction)
                    Button("结束录音并退出", action: recorder.confirmQuit)
                        .buttonStyle(RecordingButtonStyle(ink: ink, primary: true))
                        .keyboardShortcut(.defaultAction)
                }
                .padding(.top, 24)
            }
            .padding(22).frame(width: 346)
            .background {
                RoundedRectangle(cornerRadius: 16).fill(ink.paper)
                    .shadow(color: .black.opacity(0.14), radius: 20, y: 6)
            }
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(ink.line))
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
    }
}
