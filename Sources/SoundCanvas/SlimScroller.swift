import SwiftUI

/// Match sidebar.css without taking over AppKit's paging, dragging or accessibility.
final class SlimScroller: NSScroller {
    static func install(in scroll: NSScrollView) {
        guard !(scroll.verticalScroller is SlimScroller) else { return }
        scroll.verticalScroller = SlimScroller(frame: NSRect(x: 0, y: 0, width: 12, height: 100))
        scroll.hasVerticalScroller = true
    }

    override class func scrollerWidth(for controlSize: NSControl.ControlSize, scrollerStyle: NSScroller.Style) -> CGFloat {
        12
    }

    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

    // AppKit otherwise computes the knob for the system's 17pt width, offset
    // outside a narrower scroller. Keep the full lane available to the mouse.
    override func rect(for partCode: NSScroller.Part) -> NSRect {
        let part = super.rect(for: partCode)
        guard partCode == .knob || partCode == .knobSlot, part.height > 0 else { return part }
        return NSRect(x: bounds.minX, y: part.minY, width: bounds.width, height: part.height)
    }

    var thumb: NSRect {
        let knob = rect(for: .knob)
        let track = bounds.insetBy(dx: 0, dy: 4)
        guard knob.height > 0, track.height > 0 else { return .zero }
        return NSRect(x: bounds.midX - 2, y: knob.minY, width: 4, height: knob.height).intersection(track)
    }

    override func drawKnob() {
        let rect = thumb
        guard !rect.isEmpty, knobProportion < 1 else { return }
        let hovered = window.map { bounds.contains(convert($0.mouseLocationOutsideOfEventStream, from: nil)) } ?? false
        NSColor.labelColor.withAlphaComponent(hitPart == .knob ? 0.56 : (hovered ? 0.43 : 0.25)).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2).fill()
    }
}

// Install inside the scroll content, where the nearest enclosing scroll view
// is the owner. SwiftUI keeps control of offsets, lazy stacks and live follow.
private struct ScrollContentStyle: NSViewRepresentable {
    final class Marker: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil, let scroll = enclosingScrollView { SlimScroller.install(in: scroll) }
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ view: Marker, context: Context) {}
}

extension View {
    func slimScrollContent() -> some View {
        background(ScrollContentStyle().allowsHitTesting(false).accessibilityHidden(true))
    }
}
