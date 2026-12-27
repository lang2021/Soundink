import SwiftUI

/// Handle commands after the input method has had a chance to consume them.
struct QueryField: NSViewRepresentable {
    let hint: String
    @Binding var value: String
    let focus: Int
    let submit: (Bool) -> Void
    let escape: () -> Void
    var move: ((Int) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.placeholderString = hint
        field.setAccessibilityLabel(hint)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        if field.stringValue != value { field.stringValue = value }
        if focus != coordinator.focus {
            coordinator.focus = focus
            if focus > 0 {
                DispatchQueue.main.async { field.window?.makeFirstResponder(field) }
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: QueryField
        var focus = 0
        init(_ field: QueryField) { parent = field }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            parent.value = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch command {
            case #selector(NSResponder.cancelOperation(_:)): parent.escape()
            case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertLineBreak(_:)):
                parent.submit(NSApp.currentEvent?.modifierFlags.contains(.shift) == true)
            case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:)):
                guard let move = parent.move else { return false }
                move(command == #selector(NSResponder.moveDown(_:)) ? 1 : -1)
            default: return false
            }
            return true
        }
    }
}

@MainActor
final class PageSearch: ObservableObject {
    var visibleParagraph = ""
    weak var rich: HybridEditor.Coordinator?
    @Published var richActive: [String] = []
    func receiveMatches(_ body: [String: Any]) {
        guard body["query"] as? String == query, let hits = body["hits"] as? [[String: Int]] else { return }
        ranges = hits.compactMap {
            guard let from = $0["from"], let to = $0["to"], to >= from else { return nil }
            return NSRange(location: from, length: to - from)
        }
        index = body["index"] as? Int ?? 0
    }
    weak var textView: NSTextView?
    weak var formatBar: NSView?
    weak var findBar: NSView?
    private weak var previous: NSResponder?
    @Published var showing = false
    @Published var replacing = false
    @Published var focus = 0
    @Published var query = "" { didSet { update() } }
    @Published var replacement = ""
    @Published private(set) var ranges: [NSRange] = []
    @Published private(set) var index = 0

    func open(replace: Bool) {
        if !showing {
            let responder = textView?.window?.firstResponder
            // AppKit shares one field editor among all search boxes.
            previous = (responder as? NSTextView)?.delegate as? NSTextField ?? responder
        }
        showing = true
        replacing = replace
        focus += 1
        update()
    }

    func close(restore: Bool = true) {
        guard showing else { return }
        showing = false
        replacing = false
        query = ""
        replacement = ""
        if restore, let rich { rich.focus(); return }
        if restore, let view = textView {
            let target = previous
            DispatchQueue.main.async { [weak view, weak target] in
                guard let view, let window = view.window else { return }
                if let target, window.makeFirstResponder(target) { return }
                window.makeFirstResponder(view)
            }
        }
    }

    func update(from location: Int = 0) {
        if let rich { rich.search(); return }
        guard let textView else { return }
        let source = textView.string as NSString
        var matches = [NSRange]()
        var offset = 0
        while showing && !query.isEmpty && offset < source.length {
            let found = source.range(of: query, options: .caseInsensitive,
                                     range: NSRange(location: offset, length: source.length - offset))
            guard found.location != NSNotFound, found.length > 0 else { break }
            // A replace-all in reading mode must never rewrite hidden URLs or delimiters.
            var visible = true
            textView.textStorage?.enumerateAttribute(ManuscriptMarks.delimiter, in: found) { value, span, stop in
                if value != nil && textView.textStorage?.attribute(ManuscriptBlocks.cellText, at: span.location, effectiveRange: nil) == nil {
                    visible = false
                    stop.pointee = true
                }
            }
            if visible { matches.append(found) }
            offset = NSMaxRange(found)
        }
        ranges = matches
        index = matches.firstIndex { $0.location >= location } ?? 0
        paint()
    }

    func step(_ delta: Int) {
        guard !ranges.isEmpty else { return }
        index = (index + delta + ranges.count) % ranges.count
        if let rich { rich.search(index: index); return }
        paint()
    }

    private func paint() {
        guard let textView, let layout = textView.layoutManager else { return }
        layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(
            location: 0, length: (textView.string as NSString).length))
        for (i, range) in ranges.enumerated() {
            let color = i == index ? NSColor.systemOrange.withAlphaComponent(0.64)
                                   : NSColor.systemYellow.withAlphaComponent(0.33)
            layout.addTemporaryAttribute(.backgroundColor, value: color, forCharacterRange: range)
        }
        if !ranges.isEmpty { textView.scrollRangeToVisible(ranges[index]) }
        textView.needsDisplay = true
    }

    func replace(all: Bool) {
        if replacing, let rich { rich.replace(all: all); return }
        guard replacing, let view = textView, view.isEditable, !view.hasMarkedText(),
              !ranges.isEmpty else { return }
        let source = view.string as NSString
        let target = ranges[index]
        guard NSMaxRange(target) <= source.length, let last = ranges.last,
              NSMaxRange(last) <= source.length else { update(); return }
        let result = NSMutableString(string: view.string)
        if all {
            for range in ranges.reversed() { result.replaceCharacters(in: range, with: replacement) }
        }
        view.breakUndoCoalescing()
        view.insertText(all ? result as String : replacement,
                        replacementRange: all ? NSRange(location: 0, length: source.length) : target)
        view.breakUndoCoalescing()
        update(from: all ? 0 : target.location + (replacement as NSString).length)
        view.window?.makeFirstResponder(view)
    }
}

private struct FindBarBounds: NSViewRepresentable {
    let find: PageSearch
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        find.findBar = view
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}

struct FindBar: View {
    @AppStorage("interfaceLanguage") private var ui = InterfaceLanguage.zh
    @ObservedObject var find: PageSearch
    let ink: Ink
    let canReplace: Bool
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                if canReplace {
                    ToolButton(ui("显示或隐藏替换", "Toggle replace"), find.replacing ? "chevron.down" : "chevron.right") {
                        find.replacing.toggle()
                    }
                }
                QueryField(hint: ui("篇内查找", "Find in note"), value: $find.query, focus: find.focus,
                           submit: { find.step($0 ? -1 : 1) }, escape: { find.close() })
                Text(find.ranges.isEmpty ? "0 / 0" : "\(find.index + 1) / \(find.ranges.count)")
                    .monospacedDigit().font(.caption).fixedSize()
                Group {
                    ToolButton(ui("上一处", "Previous"), "chevron.up") { find.step(-1) }
                    ToolButton(ui("下一处", "Next"), "chevron.down") { find.step(1) }
                }.disabled(find.ranges.isEmpty)
                ToolButton(ui("关闭查找", "Close find"), "xmark") { find.close() }
            }
            if canReplace && find.replacing {
                HStack(spacing: 14) {
                    QueryField(hint: ui("替换为", "Replace with"), value: $find.replacement, focus: 0,
                               submit: { _ in find.replace(all: false) }, escape: { find.close() })
                    Group {
                        Button(ui("替换", "Replace")) { find.replace(all: false) }
                        Button(ui("全部替换", "Replace all")) { find.replace(all: true) }
                    }.disabled(find.ranges.isEmpty).buttonStyle(.plain).fixedSize()
                }.padding(.leading, 33).padding(.trailing, 8).frame(height: 24)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 6)
        .foregroundStyle(ink.secondary).background(ink.sidebar)
        .background(FindBarBounds(find: find))
    }
}
