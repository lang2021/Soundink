import SwiftUI

/// A sidebar selection can arrive before SwiftUI attaches the new text view.
final class ManuscriptTextView: NSTextView {
    private var pendingFocus = false

    func requestFocus() {
        guard let window else { pendingFocus = true; return }
        pendingFocus = false
        window.makeFirstResponder(self)
    }

    private static let historyEvents: [Notification.Name] = [.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange]

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        for name in Self.historyEvents {
            NotificationCenter.default.removeObserver(self, name: name, object: nil)
        }
    }

    // An undo after focus leaves the text view can finish without textDidChange.
    @objc private func historyChanged(_ notification: Notification) {
        guard notification.object as? UndoManager === undoManager,
              let coordinator = delegate as? ManuscriptView.Coordinator,
              coordinator.find.textView === self, coordinator.editor.editing,
              coordinator.editor.draft != string else { return }
        coordinator.synchronize(self)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            for name in Self.historyEvents {
                NotificationCenter.default.addObserver(self, selector: #selector(historyChanged(_:)),
                                                       name: name, object: nil)
            }
        }
        if pendingFocus, window != nil { requestFocus() }
    }
}

/// Reading and editing share the same text view, selection and scroll offset.
struct ManuscriptView: NSViewRepresentable {
    @ObservedObject var editor: JournalEditor
    let find: PageSearch
    let back: () -> Void
    let ink: NSColor
    var reading = ReadingStyle()

    func makeCoordinator() -> Coordinator { Coordinator(editor, find, back) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = ManuscriptTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        scroll.hasHorizontalScroller = false
        let text = scroll.documentView as! NSTextView
        text.isRichText = false
        text.drawsBackground = false
        text.allowsUndo = true
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.isAutomaticTextReplacementEnabled = false
        text.isHorizontallyResizable = false
        text.textContainer?.widthTracksTextView = true
        text.textContainer?.lineFragmentPadding = 0
        text.textContainerInset = NSSize(width: 0, height: 28)
        text.setAccessibilityLabel("日记正文")
        text.delegate = context.coordinator
        find.textView = text
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let text = scroll.documentView as? NSTextView else { return }
        let coordinator = context.coordinator
        let editing = editor.editing
        let value = editing ? editor.draft : editor.page?.text ?? ""
        let changed = text.string != value
        let switched = coordinator.editing != editing
        if changed { text.string = value }
        if !text.isSelectable { text.isSelectable = true }
        if text.isEditable != editing { text.isEditable = editing }
        if changed || switched || coordinator.ink != ink || coordinator.reading != reading {
            coordinator.reading = reading
            coordinator.ink = ink
            coordinator.style(text)
        }
        if switched {
            coordinator.editing = editing
            if editing {
                let origin = scroll.contentView.bounds.origin
                text.window?.makeFirstResponder(text)
                scroll.contentView.scroll(to: origin)
            } else {
                text.undoManager?.removeAllActions(withTarget: text)
                text.window?.makeFirstResponder(nil)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        let editor: JournalEditor
        var ink = NSColor.labelColor
        var editing = false
        var reading = ReadingStyle()
        let find: PageSearch
        let back: () -> Void
        init(_ editor: JournalEditor, _ find: PageSearch, _ back: @escaping () -> Void) {
            self.editor = editor
            self.find = find
            self.back = back
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard commandSelector == #selector(NSResponder.cancelOperation(_:)),
                  !textView.hasMarkedText() else { return false }
            if find.showing { find.close() }
            else { back() }
            return true
        }

        func textDidChange(_ notification: Notification) {
            guard let text = notification.object as? NSTextView, editor.editing else { return }
            synchronize(text)
        }

        func synchronize(_ text: NSTextView) {
            editor.draft = text.string
            if !text.hasMarkedText() {
                style(text)
                if find.showing { find.update(from: text.selectedRange().location) }
            }
        }

        func style(_ text: NSTextView) {
            guard let storage = text.textStorage, !text.hasMarkedText() else { return }
            let size = reading.pointSize
            let body: [NSAttributedString.Key: Any] = [
                .font: JournalFonts.base(reading, size: size, heading: false),
                .foregroundColor: ink, .paragraphStyle: JournalFonts.paragraph(reading)
            ]
            storage.beginEditing()
            storage.setAttributes(body, range: NSRange(location: 0, length: storage.length))
            // Markdown commonly separates paragraphs with an empty line.
            // Keep its character (and undo position) but shrink its visual height.
            let source = text.string as NSString
            var location = 0
            while location < source.length {
                let range = source.paragraphRange(for: NSRange(location: location, length: 0))
                if range.length == 1 && source.character(at: location) == 10 {
                    storage.addAttributes([.font: NSFont.systemFont(ofSize: size / 2),
                                           .paragraphStyle: NSParagraphStyle.default], range: range)
                }
                location = NSMaxRange(range)
            }
            var start = 0
            if storage.length > 0, editor.page?.showsHeading == true {
                let heading = source.paragraphRange(for: NSRange(location: 0, length: 0))
                let titleSize = size * (heading.length > 80 ? 21.0 : 30.0) / 16
                storage.addAttributes([.font: JournalFonts.base(reading, size: titleSize, heading: true),
                                       .paragraphStyle: JournalFonts.paragraph(reading, heading: true)], range: heading)
                JournalFonts.applyChinese(to: storage, range: heading, style: reading, size: titleSize, heading: true)
                start = NSMaxRange(heading)
            }
            JournalFonts.applyChinese(to: storage, range: NSRange(location: start, length: storage.length - start),
                                      style: reading, size: size, heading: false)
            ManuscriptMarks.apply(to: storage, style: reading, ink: ink)
            storage.endEditing()
            text.typingAttributes = body
            text.insertionPointColor = ink
        }
    }
}
