import SwiftUI

/// A sidebar selection can arrive before SwiftUI attaches the new text view.
final class ManuscriptTextView: NSTextView {
    private var pendingFocus = false

    func requestFocus() {
        guard let window else { pendingFocus = true; return }
        pendingFocus = false
        window.makeFirstResponder(self)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if pendingFocus, window != nil { requestFocus() }
    }
}

/// Reading and editing share the same text view, selection and scroll offset.
struct ManuscriptView: NSViewRepresentable {
    @ObservedObject var editor: JournalEditor
    let find: PageSearch
    let back: () -> Void
    let ink: NSColor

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
        if changed || switched || coordinator.ink != ink {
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
            editor.draft = text.string
            if !text.hasMarkedText() {
                style(text)
                if find.showing { find.update(from: text.selectedRange().location) }
            }
        }

        func style(_ text: NSTextView) {
            guard let storage = text.textStorage, !text.hasMarkedText() else { return }
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 6
            paragraph.paragraphSpacing = 3
            let body: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 16), .foregroundColor: ink, .paragraphStyle: paragraph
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
                    storage.addAttributes([.font: NSFont.systemFont(ofSize: 8),
                                           .paragraphStyle: NSParagraphStyle.default], range: range)
                }
                location = NSMaxRange(range)
            }
            if storage.length > 0, editor.page?.showsHeading == true {
                let heading = source.paragraphRange(for: NSRange(location: 0, length: 0))
                let title = NSMutableParagraphStyle()
                title.paragraphSpacing = 6
                storage.addAttributes([.font: NSFont.systemFont(ofSize: heading.length > 80 ? 21 : 30,
                                                               weight: .semibold),
                                       .paragraphStyle: title], range: heading)
            }
            storage.endEditing()
            text.typingAttributes = body
            text.insertionPointColor = ink
        }
    }
}
