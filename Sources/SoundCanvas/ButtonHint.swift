import SwiftUI

extension View {
    func buttonHint(_ text: String) -> some View {
        background(HintAnchor(text: text).allowsHitTesting(false))
    }
}

private struct HintAnchor: NSViewRepresentable {
    let text: String
    @Environment(\.isEnabled) private var enabled

    func makeNSView(context: Context) -> HintTarget { HintTarget() }
    func updateNSView(_ view: HintTarget, context: Context) {
        view.text = enabled ? text : ""
    }
}

final class HintTarget: NSView {
    var text = "" {
        didSet { if text != oldValue { ButtonHint.inWindow(window)?.leave(self) } }
    }
    private var area: NSTrackingArea?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard area == nil else { return }
        let tracking = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(tracking)
        area = tracking
    }

    override func mouseEntered(with event: NSEvent) {
        guard !text.isEmpty else { return }
        ButtonHint.inWindow(window)?.enter(self, text: text, rect: bounds)
    }
    override func mouseExited(with event: NSEvent) { ButtonHint.inWindow(window)?.leave(self) }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        ButtonHint.inWindow(window)?.leave(self)
        super.viewWillMove(toWindow: newWindow)
    }
}

/// The toolbars are too short to render hints inside their WebKit viewports.
struct ButtonHintLayer: NSViewRepresentable {
    func makeNSView(context: Context) -> ButtonHint { ButtonHint(frame: .zero) }
    func updateNSView(_ view: ButtonHint, context: Context) {}
}

final class ButtonHint: NSView {
    private static let layers = NSMapTable<NSWindow, ButtonHint>.weakToWeakObjects()
    static func inWindow(_ window: NSWindow?) -> ButtonHint? {
        guard let window else { return nil }
        return layers.object(forKey: window)
    }

    private weak var owner: NSView?
    private var lastShown = -Double.infinity
    private var pending: Task<Void, Never>?
    private var monitor: Any?
    private let bubble = Bubble()
    var visibleText: String? { bubble.superview == nil ? nil : bubble.label.stringValue }

    private final class Bubble: NSView {
        let label = NSTextField(labelWithString: "")
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func isAccessibilityElement() -> Bool { false }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    required init?(coder: NSCoder) { nil }

    override init(frame: NSRect) {
        super.init(frame: frame)
        bubble.wantsLayer = true
        bubble.layer?.cornerRadius = 6
        bubble.label.font = .systemFont(ofSize: 12)
        bubble.label.lineBreakMode = .byTruncatingTail
        bubble.addSubview(bubble.label)
    }

    private let events = [NSWindow.didResignKeyNotification, NSWindow.willCloseNotification, NSWindow.didResizeNotification]

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        dismiss()
        for name in events { NotificationCenter.default.removeObserver(self, name: name, object: window) }
        if let window, Self.inWindow(window) === self { Self.layers.removeObject(forKey: window) }
        guard let newWindow else { return }
        Self.layers.setObject(self, forKey: newWindow)
        for name in events {
            NotificationCenter.default.addObserver(self, selector: #selector(dismiss), name: name, object: newWindow)
        }
    }

    @objc private func dismiss() {
        pending?.cancel()
        pending = nil
        owner = nil
        if bubble.superview != nil {
            lastShown = ProcessInfo.processInfo.systemUptime
            bubble.removeFromSuperview()
        }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    func leave(_ view: NSView) {
        guard owner === view else { return }
        dismiss()
    }

    func enter(_ view: NSView, text: String, rect: NSRect) {
        guard let window, window === view.window, !text.isEmpty, !rect.isEmpty else { return }
        dismiss()
        let warm = ProcessInfo.processInfo.systemUptime - lastShown < 0.35
        owner = view
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]) { [weak self] event in
            self?.dismiss()
            return event
        }
        pending = Task { [weak self, weak view, weak window] in
            if !warm { try? await Task.sleep(for: .milliseconds(150)) }
            guard let self, !Task.isCancelled, let view, owner === view, let window,
                  view.window === window, !view.isHiddenOrHasHiddenAncestor else { return }
            let anchor = view.convert(rect, to: nil)
            let bounds = convert(self.bounds, to: nil).insetBy(dx: 5, dy: 4)
            let dark = view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            bubble.layer?.backgroundColor = NSColor(white: dark ? 0.94 : 0.13, alpha: 0.94).cgColor
            bubble.label.textColor = dark ? .black : .white
            bubble.label.stringValue = text
            bubble.label.sizeToFit()
            let width = min(ceil(bubble.label.frame.width) + 16, bounds.width)
            let height = ceil(bubble.label.frame.height) + 8
            guard width > 16, bounds.height >= height else { return }
            let x = min(max(bounds.minX, anchor.midX - width / 2), bounds.maxX - width)
            let below = anchor.minY - 5 - height
            let y = below >= bounds.minY ? below : anchor.maxY + 5
            let frame = NSRect(x: x, y: y, width: width, height: height)
            bubble.frame = convert(frame, from: nil)
            bubble.label.frame = bubble.bounds.insetBy(dx: 8, dy: 4)
            addSubview(bubble)
        }
    }
}
