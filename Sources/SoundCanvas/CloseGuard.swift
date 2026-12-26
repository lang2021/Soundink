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
            recorder.readyToClose() && (original?.windowShouldClose?(sender) ?? true)
        }
    }
}
