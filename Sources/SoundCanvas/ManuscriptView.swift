import SwiftUI

/// A sidebar selection can arrive before SwiftUI attaches the new text view.
final class ManuscriptTextView: NSTextView {
    private var pendingFocus = false

    // Scratch scrolls the entire editor pane and limits only the inner prose.
    // Use the actual clip width so a permanent system scrollbar also fits.
    var columnWidth = ReadingStyle().columnWidth {
        didSet { if oldValue != columnWidth { updateColumn() } }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateColumn()
    }

    private func updateColumn() {
        guard frame.width > 0 else { return }
        let margin = min(frame.width / 2, max(ReadingStyle.gutter, (frame.width - columnWidth) / 2))
        let inset = NSSize(width: margin, height: 32)
        if textContainerInset != inset { textContainerInset = inset }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        ManuscriptMarks.draw(in: self, dirtyRect: dirtyRect)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func isInMargin(_ event: NSEvent) -> Bool {
        let point = convert(event.locationInWindow, from: nil)
        return visibleRect.contains(point) && !bounds.insetBy(dx: textContainerInset.width, dy: 0).contains(point)
    }

    override func mouseDown(with event: NSEvent) {
        guard !isInMargin(event) else { return }
        prepareForClick(event)
        super.mouseDown(with: event)
    }

    func prepareForClick(_ event: NSEvent) {
        guard let coordinator = delegate as? ManuscriptView.Coordinator,
              coordinator.find.textView === self, !coordinator.editor.raw, !isEditable else { return }
        coordinator.editor.edit()
        guard coordinator.editor.editing else { return }
        isEditable = true
        window?.makeFirstResponder(self)
        // Start with a fresh caret. AppKit then handles drag, word and paragraph selection.
        if event.clickCount == 1 && !event.modifierFlags.contains(.shift) {
            let index = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
            if index != NSNotFound { setSelectedRange(NSRange(location: index, length: 0)) }
        }
    }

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
    var selectionColor: NSColor? = nil
    var reading = ReadingStyle()
    var leave: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(editor, find, back) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = ManuscriptTextView.scrollableTextView()
        scroll.drawsBackground = false
        SlimScroller.install(in: scroll)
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
        text.setAccessibilityLabel("笔记正文")
        text.delegate = context.coordinator
        text.layoutManager?.delegate = context.coordinator
        find.textView = text
        context.coordinator.watchClicks(in: scroll)
        return scroll
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        coordinator.stopWatching()
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let text = scroll.documentView as? ManuscriptTextView else { return }
        text.columnWidth = reading.columnWidth
        let coordinator = context.coordinator
        let highlight = selectionColor ?? NSColor.selectedTextBackgroundColor
        if text.selectedTextAttributes[.backgroundColor] as? NSColor != highlight {
            text.selectedTextAttributes[.backgroundColor] = highlight
        }
        coordinator.leave = leave
        let editing = editor.editing
        let value = editing ? editor.draft : editor.displayedText ?? ""
        let modeChanged = coordinator.sourceMode != editor.sourceMode
        let selection = modeChanged ? editor.page?.mappedSelection(text.selectedRange(), toSource: editor.sourceMode) : nil
        // The caret may be pages away from the paragraph being read. Anchor the
        // viewport to a character, since headings and blank lines change height.
        var anchor: Int?
        if modeChanged, scroll.contentView.bounds.minY > 0, let page = editor.page,
           let layout = text.layoutManager, let container = text.textContainer {
            let point = NSPoint(x: 1, y: scroll.contentView.bounds.minY - text.textContainerOrigin.y + 1)
            let index = layout.characterIndex(for: point, in: container, fractionOfDistanceBetweenInsertionPoints: nil)
            if index != NSNotFound {
                anchor = page.mappedSelection(NSRange(location: index, length: 0), toSource: editor.sourceMode).location
            }
        }
        coordinator.sourceMode = editor.sourceMode
        let changed = text.string != value
        let switched = coordinator.editing != editing
        if changed { text.string = value }
        if !text.isSelectable { text.isSelectable = true }
        if text.isEditable != editing { text.isEditable = editing }
        if changed || modeChanged || (switched && !editing) || coordinator.ink != ink || coordinator.reading != reading {
            coordinator.reading = reading
            coordinator.ink = ink
            coordinator.style(text)
        }
        if let selection {
            text.setSelectedRange(selection)
            if let anchor, anchor < value.utf16.count, let layout = text.layoutManager,
               let container = text.textContainer {
                let glyph = layout.glyphIndexForCharacter(at: anchor)
                let line = layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
                text.scroll(NSPoint(x: 0, y: line.minY + text.textContainerOrigin.y))
            } else {
                text.scroll(.zero)
            }
        }
        if switched {
            coordinator.editing = editing
            if editing {
                guard text.window?.firstResponder !== text else { return }
                let origin = scroll.contentView.bounds.origin
                text.window?.makeFirstResponder(text)
                scroll.contentView.scroll(to: origin)
            } else {
                text.undoManager?.removeAllActions(withTarget: text)
                if text.window?.firstResponder === text { text.window?.makeFirstResponder(nil) }
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate, @MainActor NSLayoutManagerDelegate {
        // Drop only the glyphs. NSTextStorage and all NSTextView ranges remain in Markdown.
        func layoutManager(_ layout: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
                           properties: UnsafePointer<NSLayoutManager.GlyphProperty>,
                           characterIndexes indices: UnsafePointer<Int>, font: NSFont,
                           forGlyphRange range: NSRange) -> Int {
            guard let storage = layout.textStorage, !sourceMode, range.length > 0 else { return 0 }
            var updated: [NSLayoutManager.GlyphProperty]?
            var run = NSRange()
            var hidden = false
            for i in 0..<range.length {
                let index = indices[i]
                if !NSLocationInRange(index, run) {
                    hidden = storage.attribute(ManuscriptMarks.delimiter, at: index, effectiveRange: &run) != nil
                }
                if hidden {
                    if updated == nil { updated = Array(UnsafeBufferPointer(start: properties, count: range.length)) }
                    updated?[i] = .null
                }
            }
            guard let updated else { return 0 }
            layout.setGlyphs(glyphs, properties: updated, characterIndexes: indices, font: font, forGlyphRange: range)
            return range.length
        }

        let editor: JournalEditor
        var ink = NSColor.labelColor
        var editing = false
        var sourceMode = false
        var reading = ReadingStyle()
        let find: PageSearch
        let back: () -> Void
        init(_ editor: JournalEditor, _ find: PageSearch, _ back: @escaping () -> Void) {
            self.editor = editor
            self.find = find
            self.back = back
        }

        var leave: () -> Void = {}
        private var clickMonitor: Any?

        // Clicks on non-focusable SwiftUI surfaces do not send textDidEndEditing.
        // Formatting and find/replace share the manuscript selection and undo session.
        func watchClicks(in scroll: NSScrollView) {
            clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self, weak scroll] event in
                guard let self, let scroll, let window = scroll.window, event.window === window,
                      editor.editing, find.textView === scroll.documentView else { return event }
                // The column margins now receive wheel events. Keep clicking
                // them equivalent to clicking outside, except on the thumb.
                if let text = scroll.documentView as? ManuscriptTextView, text.isInMargin(event) {
                    if let bar = scroll.verticalScroller, !bar.isHidden,
                       bar.bounds.contains(bar.convert(event.locationInWindow, from: nil)) { return event }
                    leave()
                    return event
                }
                let controls = [scroll, find.formatBar, find.findBar].compactMap { $0 }
                if !controls.contains(where: {
                    $0.window === window && $0.bounds.contains($0.convert(event.locationInWindow, from: nil))
                }) { leave() }
                return event
            }
        }

        func stopWatching() {
            if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
            clickMonitor = nil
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
            var body: [NSAttributedString.Key: Any] = [
                .font: JournalFonts.base(reading, size: size, heading: false),
                .foregroundColor: ink, .paragraphStyle: JournalFonts.paragraph(reading)
            ]
            // Leave default font kerning intact when the user has not adjusted spacing.
            if reading.letterSpacing != 0 { body[.kern] = reading.letterSpacing }
            defer {
                text.layoutManager?.invalidateGlyphs(forCharacterRange: NSRange(location: 0, length: storage.length),
                                                     changeInLength: 0, actualCharacterRange: nil)
            }
            if sourceMode {
                body[.font] = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
                storage.setAttributes(body, range: NSRange(location: 0, length: storage.length))
                text.typingAttributes = body
                text.insertionPointColor = ink
                return
            }
            storage.beginEditing()
            storage.setAttributes(body, range: NSRange(location: 0, length: storage.length))
            // Markdown commonly separates paragraphs with an empty line.
            // Keep its character (and undo position) but shrink its visual height.
            let source = text.string as NSString
            let gap = NSMutableParagraphStyle()
            gap.minimumLineHeight = reading.paragraphGap
            gap.maximumLineHeight = reading.paragraphGap
            var location = 0
            while location < source.length {
                let range = source.paragraphRange(for: NSRange(location: location, length: 0))
                if range.length <= 2 && source.substring(with: range).allSatisfy(\.isNewline) {
                    storage.addAttributes([.font: NSFont.systemFont(ofSize: size / 2),
                                           .paragraphStyle: gap], range: range)
                }
                location = NSMaxRange(range)
            }
            var start = 0
            if storage.length > 0, editor.page?.showsHeading == true {
                let heading = source.paragraphRange(for: NSRange(location: 0, length: 0))
                let titleSize = reading.headingSize(1)
                storage.addAttributes([.font: JournalFonts.base(reading, size: titleSize, heading: true),
                                       .paragraphStyle: JournalFonts.paragraph(reading, level: 1)], range: heading)
                JournalFonts.applyChinese(to: storage, range: heading, style: reading, size: titleSize, heading: true)
                start = NSMaxRange(heading)
            }
            JournalFonts.applyChinese(to: storage, range: NSRange(location: start, length: storage.length - start),
                                      style: reading, size: size, heading: false)
            ManuscriptMarks.apply(to: storage, style: reading, ink: ink,
                                  editingAt: editor.editing ? text.selectedRange().location : nil)
            storage.endEditing()
            text.typingAttributes = body
            text.insertionPointColor = ink
        }
    }
}
