import SwiftUI
import XCTest
@testable import SoundCanvas

final class JournalToolsTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let stamp = "2026年12月26日 星期六 15:00:00"

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: root.path) { try FileManager.default.removeItem(at: root) }
    }

    private func fixture(_ id: String, _ text: String) throws -> Entry {
        let folder = root.appending(path: id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(stamp.utf8).write(to: folder.appending(path: "started"))
        try Data(id.utf8).write(to: folder.appending(path: "audio.wav"))
        try Data("# \(stamp)\n\n\(text)".utf8).write(to: folder.appending(path: "original.md"))
        return try Entry(folder)
    }

    @MainActor
    func testSourceTogglePreservesSelectionAndCurrentMarkdown() throws {
        let entry = try fixture("source", "海风🌊。第二句 **海风**\n\n结尾")
        let original = try entry.read()
        let editor = JournalEditor()
        try editor.open(entry)
        let page = try XCTUnwrap(editor.page)
        let needle = "**海风**"
        let selection = (page.text as NSString).range(of: needle)
        let source = page.mappedSelection(selection, toSource: true)
        XCTAssertEqual((original as NSString).substring(with: source), needle)
        XCTAssertEqual(page.mappedSelection(source, toSource: false), selection)
        editor.toggleSource()
        XCTAssertEqual(editor.displayedText, original)
        editor.edit()
        try editor.save()
        XCTAssertEqual(try entry.revisions().count, 1)
        editor.edit()
        editor.draft += "\n\n- [ ] 继续记录"
        let latest = original + "\n\n- [ ] 继续记录"
        XCTAssertEqual(SaveStatus(editor, external: false), .dirty)
        XCTAssertEqual(editor.snapshot, latest)
        let out = root.appending(path: "export.md")
        try JournalOutput.write(try XCTUnwrap(editor.snapshot), to: out, root: entry.original.deletingLastPathComponent())
        XCTAssertEqual(try Data(contentsOf: out), Data(latest.utf8))
        try editor.save()
        let fresh = try Entry(entry.original.deletingLastPathComponent())
        try editor.open(fresh)
        XCTAssertTrue(editor.sourceMode)
        XCTAssertEqual(editor.displayedText, latest)
        XCTAssertEqual(SaveStatus(editor, external: false), .saved)
        XCTAssertEqual(try fresh.revisions().count, 2)
        XCTAssertEqual(try fresh.read(raw: true), original)
        editor.toggleSource()
        XCTAssertEqual(editor.snapshot, latest)
        XCTAssertFalse(try XCTUnwrap(editor.displayedText).contains(stamp))
        editor.toggleSource()
        try editor.open(try fixture("other", "# 另一篇"))
        XCTAssertFalse(editor.sourceMode)
    }

    @MainActor
    func testSourceSwitchKeepsScrolledParagraphInView() async throws {
        _ = NSApplication.shared
        let body = (1...100).map { "第\($0)段内容和 Markdown" }.joined(separator: "\n\n")
        let entry = try fixture("long", "# 标题\n\n" + body)
        let editor = JournalEditor()
        try editor.open(entry)
        let find = PageSearch()
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 480, height: 260),
                              styleMask: .borderless, backing: .buffered, defer: false)
        let host = NSHostingView(rootView: ManuscriptView(editor: editor, find: find, back: {}, ink: .labelColor))
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let text = try XCTUnwrap(find.textView)
        let scroll = try XCTUnwrap(text.enclosingScrollView)
        XCTAssertTrue(scroll.hasVerticalScroller)
        XCTAssertFalse(scroll.hasHorizontalScroller)
        XCTAssertEqual(text.textContainerInset.width, 24)
        window.setContentSize(.init(width: 1160, height: 260))
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(scroll.frame.width, 1160, accuracy: 1)
        let layout = try XCTUnwrap(text.layoutManager)
        let container = try XCTUnwrap(text.textContainer)
        XCTAssertEqual(container.size.width, 720, accuracy: 1)
        XCTAssertEqual(text.textContainerOrigin.x, (text.bounds.width - container.size.width) / 2, accuracy: 1)
        layout.ensureLayout(for: container)
        let margin = scroll.convert(NSPoint(x: 20, y: 80), to: nil)
        let receiver = try XCTUnwrap(window.contentView?.hitTest(margin))
        let wheel = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                          wheel1: -160, wheel2: 0, wheel3: 0))
        receiver.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: wheel)))
        for _ in 0..<20 where scroll.contentView.bounds.minY == 0 {
            try await Task.sleep(for: .milliseconds(15))
        }
        XCTAssertGreaterThan(scroll.contentView.bounds.minY, 0, "Wheel target \(receiver), frame \(text.frame)")
        XCTAssertFalse(editor.editing)
        let bar = try XCTUnwrap(scroll.verticalScroller as? SlimScroller)
        XCTAssertEqual(bar.bounds.width, 12)
        XCTAssertEqual(bar.thumb.width, 4)
        XCTAssertTrue(bar.bounds.insetBy(dx: 0, dy: 4).contains(bar.thumb))
        XCTAssertEqual(bar.rect(for: .knob).width, bar.bounds.width)
        for x in [1.0, 6.0, 11.0] {
            let point = bar.convert(NSPoint(x: x, y: bar.thumb.midY), to: nil)
            XCTAssertEqual(bar.testPart(point), .knob)
        }
        let target = "第60段"
        func targetRect() -> NSRect {
            let range = (text.string as NSString).range(of: target)
            let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            return layout.boundingRect(forGlyphRange: glyphs, in: container)
                .offsetBy(dx: text.textContainerOrigin.x, dy: text.textContainerOrigin.y)
        }
        text.setSelectedRange(.init())
        text.scroll(NSPoint(x: 0, y: targetRect().minY - 48))
        XCTAssertTrue(text.visibleRect.intersects(targetRect()))
        for mode in [true, false] {
            editor.toggleSource()
            host.layoutSubtreeIfNeeded()
            XCTAssertEqual(editor.sourceMode, mode)
            XCTAssertEqual(text.string, editor.displayedText)
            XCTAssertTrue(text.visibleRect.intersects(targetRect()), "Visible \(text.visibleRect), target \(targetRect())")
        }
    }

    @MainActor
    func testSourceConflictRetainsDraftAndNeverReportsSaved() throws {
        let entry = try fixture("conflict", "正文")
        let editor = JournalEditor()
        try editor.open(entry)
        editor.toggleSource()
        editor.edit()
        editor.draft += "本地"
        let snapshot = editor.snapshot
        try entry.revise("外部", basedOn: entry.document().base)
        XCTAssertEqual(SaveStatus(editor, external: true), .external)
        XCTAssertThrowsError(try editor.save()) { editor.saveError = $0.localizedDescription }
        editor.toggleSource()
        XCTAssertTrue(editor.sourceMode && editor.dirty)
        XCTAssertEqual(editor.snapshot, snapshot)
        XCTAssertEqual(SaveStatus(editor, external: true), .failed)
    }

    @MainActor
    func testFirstClickPlacesCaretAndClickAwaySavesOnce() async throws {
        let app = NSApplication.shared
        let entry = try fixture("click", "# 日记\n\n中英文 Hello 🌊，保留后文。\n\n最后一段不能消失。")
        let editor = JournalEditor()
        try editor.open(entry)
        let source = try entry.read()
        let find = PageSearch()
        var exits = 0
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 440),
                              styleMask: .titled, backing: .buffered, defer: false)
        let view = ManuscriptView(editor: editor, find: find, back: {}, ink: .labelColor, leave: {
            do {
                try editor.save()
                exits += 1
            } catch { XCTFail(error.localizedDescription) }
        })
        let host = NSHostingView(rootView: view.padding(40))
        host.sizingOptions = []
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 440))
        window.contentView = container
        host.frame = container.bounds
        container.addSubview(host)
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let text = try XCTUnwrap(find.textView as? ManuscriptTextView)
        let original = text.string
        let position = NSPoint(x: 85, y: 96)
        let index = text.characterIndexForInsertion(at: position)
        XCTAssertLessThan(index, original.utf16.count)
        @MainActor func mouse(_ type: NSEvent.EventType, at point: NSPoint) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        let bar = NSView(frame: NSRect(x: 0, y: 395, width: 600, height: 36))
        container.addSubview(bar)
        find.formatBar = bar
        let outside = NSPoint(x: 12, y: 100)
        for pass in 0...1 {
            let down = try mouse(.leftMouseDown, at: text.convert(position, to: nil))
            XCTAssertTrue(text.acceptsFirstMouse(for: down))
            text.prepareForClick(down)
            host.layoutSubtreeIfNeeded()
            XCTAssertTrue(text.isEditable && editor.editing)
            XCTAssertEqual(text.selectedRange(), NSRange(location: index, length: 0))
            if pass == 1 {
                text.insertText("舟", replacementRange: text.selectedRange())
                let expected = (original as NSString).replacingCharacters(in: NSRange(location: index, length: 0), with: "舟")
                XCTAssertEqual(editor.draft, expected)
                let tool = bar.convert(NSPoint(x: 20, y: 12), to: nil)
                app.sendEvent(try mouse(.leftMouseDown, at: tool))
                app.sendEvent(try mouse(.leftMouseUp, at: tool))
                XCTAssertTrue(editor.editing)
                XCTAssertEqual(exits, pass)
            }
            let margin = text.convert(NSPoint(x: 10, y: 60), to: nil)
            let click = pass == 0 ? outside : margin
            app.sendEvent(try mouse(.leftMouseDown, at: click))
            app.sendEvent(try mouse(.leftMouseUp, at: click))
            host.layoutSubtreeIfNeeded()
            XCTAssertFalse(editor.editing)
            XCTAssertEqual(exits, pass + 1)
            let fresh = try Entry(entry.original.deletingLastPathComponent())
            XCTAssertEqual(try fresh.revisions().count, pass + 1)
            XCTAssertEqual(try fresh.read(raw: true), source)
            if pass == 1 {
                XCTAssertTrue(try fresh.read().contains("舟"))
                XCTAssertTrue(try fresh.read().hasSuffix("最后一段不能消失。"))
            }
        }
    }

    @MainActor
    func testRenderedMarkdownKeepsSourceOffsetsAndLiteralHashes() async throws {
        _ = NSApplication.shared
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appending(path: "散步.md")
        let sample = "# 清晨🌅\n\n> 出发\n\n## 沿途\n\n- **风景** #标签\n\n`# 示例`\n\n```md\n# 原样\n**原样**\n```\n\n### 结束\n"
        try Data(sample.utf8).write(to: url)
        let entry = try XCTUnwrap(Entry.list(in: root).first)
        let editor = JournalEditor()
        try editor.open(entry, root: root)
        let find = PageSearch()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 600),
                              styleMask: .titled, backing: .buffered, defer: false)
        let host = NSHostingView(rootView: ManuscriptView(editor: editor, find: find, back: {}, ink: .labelColor))
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let text = try XCTUnwrap(find.textView)
        let layout = try XCTUnwrap(text.layoutManager)
        let container = try XCTUnwrap(text.textContainer)
        func glyph(_ token: String) -> Int {
            layout.ensureLayout(for: container)
            return layout.glyphIndexForCharacter(at: (text.string as NSString).range(of: token).location)
        }
        let markers = ["# 清晨", "> 出发", "## 沿途", "- **", "**风景", "### 结束"]
        for token in markers { XCTAssertTrue(layout.propertyForGlyph(at: glyph(token)).contains(.null), token) }
        for token in ["#标签", "# 示例", "# 原样", "**原样**", "清晨", "沿途", "风景"] {
            XCTAssertFalse(layout.propertyForGlyph(at: glyph(token)).contains(.null), token)
        }
        XCTAssertEqual(layout.location(forGlyphAt: glyph("沿途")).x, 0, accuracy: 0.5)
        let bounds = layout.boundingRect(forGlyphRange: NSRange(location: glyph("沿途"), length: 1), in: container)
        let point = NSPoint(x: text.textContainerOrigin.x + bounds.minX + 1, y: text.textContainerOrigin.y + bounds.midY)
        XCTAssertEqual(text.characterIndexForInsertion(at: point), (sample as NSString).range(of: "沿途").location)
        XCTAssertEqual(text.string, sample)
        XCTAssertFalse(JournalPreview(entry).detail.contains("##"))
        find.open(replace: false)
        find.query = "#"
        XCTAssertEqual(find.ranges.count, 3, "Only the tag and two literal code examples are visible")
        find.close(restore: false)
        let selection = (sample as NSString).range(of: "风景")
        text.setSelectedRange(selection)
        editor.toggleSource()
        try await Task.sleep(for: .milliseconds(80))
        for token in markers { XCTAssertFalse(layout.propertyForGlyph(at: glyph(token)).contains(.null), token) }
        XCTAssertEqual(text.selectedRange(), selection)
        editor.toggleSource()
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertTrue(layout.propertyForGlyph(at: glyph("## 沿途")).contains(.null))
        XCTAssertEqual(try Data(contentsOf: url), Data(sample.utf8))
        editor.edit()
        try await Task.sleep(for: .milliseconds(80))
        text.insertText("小桥", replacementRange: selection)
        try editor.save()
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), sample.replacingOccurrences(of: "风景", with: "小桥"))
    }

    @MainActor
    func testNativeTableFindAndSourceSyntax() throws {
        let source = "| 名称 | 值 |\n| :--- | ---: |\n| [链接](https://example.org/表中词语) | 表中词语 |"
        let view = NSTextView(frame: NSRect(x: 0,y: 0,width: 600,height: 420))
        view.string = source
        let storage = try XCTUnwrap(view.textStorage)
        ManuscriptMarks.apply(to: storage, style: ReadingStyle(), ink: .labelColor)
        let blocks = ManuscriptBlocks.parse(storage, style: ReadingStyle(), ink: .labelColor) { _ in nil }
        ManuscriptBlocks.layout(blocks, in: storage, width: 550, reveal: nil)
        let find = PageSearch()
        find.textView = view
        find.open(replace: false)
        find.query = "表中词语"
        XCTAssertEqual(find.ranges, [(source as NSString).range(of: "表中词语", options: .backwards)])
        find.query = "https://"
        XCTAssertTrue(find.ranges.isEmpty)
        storage.setAttributes([:], range: NSRange(location: 0, length: storage.length))
        find.query = "---:"
        XCTAssertEqual(find.ranges.count, 1)
    }

    @MainActor
    func testArticleBlocksPreserveMarkdownAndReflow() async throws {
        let dir = root.appending(path: "attachments")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = root.appending(path: "article.md")
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 800, pixelsHigh: 400,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: dir.appending(path: "图 1.png"))
        let markdown = """
        ---
        title: "文章"
        tags: [x]
        ---

        ## 测试🌊

        ![封面](attachments/图%201.png)

        | 项目 | 说明 |
        | --- | :---: |
        | **第一批** | 甲\\|乙 |

        ---

        - **Understanding gap. **正文

        ![不存在](missing.jpg)

        ![远程](https://example.com/image.png)

        ```md
        ![代码](attachments/图%201.png)
        | 表 | 格 |
        | -- | -- |
        ```
        """.replacingOccurrences(of: "\n", with: "\r\n")
        try Data(markdown.utf8).write(to: file)
        let storage = NSMutableAttributedString(string: markdown)
        let style = ReadingStyle()
        ManuscriptMarks.apply(to: storage, style: style, ink: .labelColor)
        let blocks = ManuscriptBlocks.parse(storage, style: style, ink: .labelColor) { line in
            ManuscriptBlocks.decode(line, file: file).map { NSImage(cgImage: $0, size: .zero) }
        }
        XCTAssertEqual(blocks.count, 7)
        let rows = blocks.compactMap { block -> [String]? in
            guard case .row(let cells, _, _) = block.kind else { return nil }
            return cells.map(\.string)
        }
        XCTAssertEqual(rows, [["项目", "说明"], ["第一批", "甲|乙"]])
        func offset(_ token: String) -> Int { (markdown as NSString).range(of: token).location }
        let font = try XCTUnwrap(storage.attribute(.font, at: offset("title:"), effectiveRange: nil) as? NSFont)
        XCTAssertLessThan(font.pointSize, style.pointSize)
        XCTAssertNotNil(storage.attribute(ManuscriptMarks.delimiter, at: offset("**Understanding"), effectiveRange: nil))
        for width: CGFloat in [600, 440] {
            ManuscriptBlocks.layout(blocks, in: storage, width: width, reveal: nil)
            let para = storage.attribute(.paragraphStyle, at: offset("![封面]"), effectiveRange: nil) as? NSParagraphStyle
            XCTAssertEqual(para?.minimumLineHeight, width / 2)
            for token in ["![不存在]", "![远程]", "![代码]", "| 表 |"] {
                XCTAssertNil(storage.attribute(ManuscriptBlocks.key, at: offset(token), effectiveRange: nil))
            }
        }
        XCTAssertEqual(storage.string, markdown)
        let editor = JournalEditor()
        try editor.open(Entry.openedMarkdown(file))
        let find = PageSearch()
        let host = NSHostingView(rootView: ManuscriptView(editor: editor, find: find, back: {}, ink: .labelColor))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 620),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let text = try XCTUnwrap(find.textView)
        let coordinator = try XCTUnwrap(text.delegate as? ManuscriptView.Coordinator)
        await coordinator.imagesTask?.value
        let live = try XCTUnwrap(text.textStorage)
        XCTAssertNotNil(live.attribute(ManuscriptBlocks.key, at: offset("![封面]"), effectiveRange: nil))
        XCTAssertEqual(text.string, markdown)
        editor.toggleSource()
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertNil(live.attribute(ManuscriptBlocks.key, at: offset("| 项目"), effectiveRange: nil))
        XCTAssertEqual(text.string, markdown)
        editor.toggleSource()
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertNotNil(live.attribute(ManuscriptBlocks.key, at: offset("![封面]"), effectiveRange: nil))
        XCTAssertEqual(try Data(contentsOf: file), Data(markdown.utf8))
    }

    @MainActor
    func testRenderedMarkdownStylesAndLinkEditing() throws {
        let sample = "## **沿途🌊** ##\r\n\r\n> 引用\r\n\r\n1. 记录\r\n2. 照片\r\n\r\n- [x] 完成\r\n\r\n[路线](map.md) 和 ~~旧~~\r\n\r\n\\# 文本"
        let source = sample as NSString
        func offset(_ token: String) -> Int { source.range(of: token).location }
        func render(caret: Int? = nil) -> NSAttributedString {
            let storage = NSMutableAttributedString(string: sample)
            ManuscriptMarks.apply(to: storage, style: ReadingStyle(), ink: .labelColor, editingAt: caret)
            return storage
        }
        let result = render()
        for token in ["## **", "**沿", "** ##", "##\r", "> 引用", "1.", "2.", "[x]", "map.md", "~~旧"] {
            XCTAssertNotNil(result.attribute(ManuscriptMarks.delimiter, at: offset(token), effectiveRange: nil), token)
        }
        for token in ["沿途", "🌊", "引用", "完成", "路线", "旧", "# 文本"] {
            XCTAssertNil(result.attribute(ManuscriptMarks.delimiter, at: offset(token), effectiveRange: nil), token)
        }
        let font = result.attribute(.font, at: offset("沿途"), effectiveRange: nil) as? NSFont
        XCTAssertEqual(font?.pointSize, ReadingStyle().headingSize(2))
        let task = result.attribute(.paragraphStyle, at: offset("完成"), effectiveRange: nil) as? NSParagraphStyle
        XCTAssertGreaterThan(try XCTUnwrap(task).headIndent, 0)
        let editing = render(caret: offset("map.md") + 1)
        XCTAssertNil(editing.attribute(ManuscriptMarks.delimiter, at: offset("map.md"), effectiveRange: nil))
        XCTAssertEqual(result.string, sample)
    }

    @MainActor
    func testToolbarUndoAndStyleDoNotCreateHistory() async throws {
        _ = NSApplication.shared
        let entry = try fixture("reading", "# 标题\n\n海风🌊，今天很好。")
        let editor = JournalEditor()
        try editor.open(entry)
        let original = try entry.read()
        let find = PageSearch()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 400),
                              styleMask: .titled, backing: .buffered, defer: false)
        var view = ManuscriptView(editor: editor, find: find, back: {}, ink: .labelColor)
        let host = NSHostingView(rootView: view)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let text = try XCTUnwrap(find.textView)
        text.setSelectedRange((text.string as NSString).range(of: "海风🌊"))
        MarkdownAction.bold.apply(to: text, editor: editor)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(editor.editing && editor.dirty)
        XCTAssertTrue(editor.draft.contains("**海风🌊**"))
        let draft = editor.snapshot
        let selection = text.selectedRange()
        view.reading = ReadingStyle(family: .serif, size: 22, letterSpacing: 1.5, lineHeight: 2)
        host.rootView = view
        host.layoutSubtreeIfNeeded()
        XCTAssertTrue(text === find.textView)
        let storage = try XCTUnwrap(text.textStorage)
        XCTAssertEqual(storage.attribute(.kern, at: selection.location, effectiveRange: nil) as? Double, 1.5)
        view.reading.letterSpacing = 0
        host.rootView = view
        host.layoutSubtreeIfNeeded()
        XCTAssertNil(storage.attribute(.kern, at: selection.location, effectiveRange: nil))
        XCTAssertEqual(editor.snapshot, draft)
        XCTAssertEqual(text.selectedRange(), selection)
        let undo = try XCTUnwrap(text.undoManager)
        undo.undo()
        XCTAssertFalse(editor.dirty)
        XCTAssertEqual(editor.snapshot, original)
        undo.redo()
        XCTAssertEqual(editor.snapshot, draft)
        undo.undo()
        try editor.save()
        let reopened = try Entry(entry.original.deletingLastPathComponent())
        XCTAssertEqual(try reopened.read(), original)
        XCTAssertEqual(try reopened.revisions().count, 1)
    }

    @MainActor
    func testSearchCurrentOnlyAndPersistentOrder() async throws {
        let a = try fixture("2026-12-26_a", "# 海面\n\n海面")
        let b = try fixture("b", "# hello\n" + String(repeating: "前", count: 10000) + "海面")
        let c = try fixture("c", "海面")
        try c.revise("陆地", basedOn: c.document().base)
        let entries = [a, b, try Entry(c.original.deletingLastPathComponent())]
        let matches = await LibrarySearch.matches("海面", in: entries)
        XCTAssertEqual(matches, [a.id, b.id])
        let english = await LibrarySearch.matches("HELLO", in: entries)
        XCTAssertEqual(english, [b.id])
        let dates = await LibrarySearch.matches("星期六", in: entries)
        XCTAssertEqual(dates.count, 3)
        let name = UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let library = LibrarySearch(defaults: defaults, root: root)
        library.toggle(c.id)
        library.toggle(b.id)
        try b.revise("# 新标题", basedOn: b.document().base)
        let reopened = LibrarySearch(defaults: defaults, root: root)
        for (index, entry) in [a, entries[2], try Entry(b.original.deletingLastPathComponent())].enumerated() {
            let date = Date(timeIntervalSince1970: Double(1000 + index * 60))
            try Entry.files.setAttributes([.modificationDate: date], ofItemAtPath: XCTUnwrap(entry.current).path)
        }
        let fresh = try [a, b, c].map { try Entry($0.original.deletingLastPathComponent()) }
        XCTAssertEqual(reopened.visible(fresh).map(\.id), [b.id, c.id, a.id])
        reopened.toggle(c.id)
        reopened.toggle(b.id)
        XCTAssertEqual(reopened.visible(fresh).map(\.id), [b.id, c.id, a.id])
    }

    @MainActor
    func testClipboardPathsAndExportUseExactViewedVersion() throws {
        let initial = try fixture("a", "原稿")
        try initial.revise("# 海边/记录\n\n你好 Hello", basedOn: initial.document().base)
        let entry = try Entry(initial.original.deletingLastPathComponent())
        let editor = JournalEditor()
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        for raw in [true, false] {
            try editor.open(entry, raw: raw)
            let expected = try entry.read(raw: raw)
            XCTAssertTrue(JournalOutput.copy(try XCTUnwrap(editor.snapshot), to: clipboard))
            XCTAssertEqual(clipboard.string(forType: .string), expected)
            let file = try XCTUnwrap(editor.visibleFile)
            XCTAssertEqual(file.pathExtension, "md")
            XCTAssertTrue(JournalOutput.copy(file.path, to: clipboard))
            XCTAssertEqual(try String(contentsOfFile: XCTUnwrap(clipboard.string(forType: .string)),
                                      encoding: .utf8), expected)
        }
        editor.edit()
        editor.draft += "舟"
        XCTAssertNil(editor.visibleFile)
        let draft = try XCTUnwrap(editor.snapshot)
        XCTAssertTrue(JournalOutput.copy(draft, to: clipboard))
        XCTAssertEqual(clipboard.string(forType: .string), try entry.read() + "舟")
        XCTAssertEqual(JournalOutput.filename(draft, started: stamp), "海边-记录.md")
        let output = root.appending(path: "export.md")
        let library = entry.original.deletingLastPathComponent()
        try JournalOutput.write(draft, to: output, root: library)
        XCTAssertEqual(try Data(contentsOf: output), Data(draft.utf8))
        XCTAssertThrowsError(try JournalOutput.write(draft, to: entry.original, root: library))
        XCTAssertEqual(try Entry(library).revisions().count, 2)
        XCTAssertFalse(try entry.read().hasSuffix("舟"))
    }

    func testPlainTextKeepsParagraphs() {
        let marked = ##"<span style="color:#175CD3">==预算还没确认==</span>。明天回电。"##
        XCTAssertEqual(JournalOutput.plain(marked), "预算还没确认。明天回电。")
        XCTAssertEqual(JournalOutput.plain("\u{60}==示例==\u{60}"), "==示例==")
        let page = JournalPage(markdown: marked, started: "测试")
        XCTAssertEqual(page.text, marked)
        XCTAssertEqual(page.markdown(for: page.text), marked)
        let md = "# 海岸\n\n- **上海** and *hello*\n1. [走走](https://example.com)\n\n再见！\n"
        XCTAssertEqual(JournalOutput.plain(md), "海岸\n\n上海 and hello\n走走\n\n再见！\n")
    }

    @MainActor
    func testNewRevisionAndInPlaceChangeCannotClobberDraft() throws {
        let entry = try fixture("a", "原文")
        let editor = JournalEditor()
        try editor.open(entry)
        XCTAssertFalse(editor.changedOnDisk(entry))
        editor.edit()
        editor.draft += "末字"
        try Data("磁盘修改".utf8).write(to: entry.original)
        XCTAssertTrue(editor.changedOnDisk(entry))
        XCTAssertThrowsError(try editor.save())
        XCTAssertTrue(editor.draft.hasSuffix("末字"))
        editor.cancel()
        try editor.open(entry)
        editor.edit()
        editor.draft += "草稿"
        try Data("校对".utf8).write(to: entry.corrected)
        let fresh = try Entry(entry.original.deletingLastPathComponent())
        XCTAssertTrue(editor.changedOnDisk(fresh))
        XCTAssertThrowsError(try editor.save())
        XCTAssertTrue(editor.dirty)
        XCTAssertEqual(try fresh.read(), "校对")
        XCTAssertFalse(fresh.hasEdits)
    }

    @MainActor
    func testCompositionOwnsReturnAndArrowKeys() {
        _ = NSApplication.shared
        var invoked = false
        let field = QueryField(hint: "搜索", value: .constant(""), focus: 0,
                               submit: { _ in invoked = true }, escape: { invoked = true },
                               move: { _ in invoked = true })
        let coordinator = field.makeCoordinator()
        let control = NSTextField()
        let view = NSTextView()
        view.setMarkedText("zhou", selectedRange: NSRange(location: 4, length: 0),
                           replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(view.hasMarkedText())
        for command in [#selector(NSResponder.insertNewline(_:)), #selector(NSResponder.moveDown(_:)),
                        #selector(NSResponder.cancelOperation(_:))] {
            XCTAssertFalse(coordinator.control(control, textView: view, doCommandBy: command))
        }
        XCTAssertFalse(invoked)
        view.unmarkText()
        XCTAssertTrue(coordinator.control(control, textView: view, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        XCTAssertTrue(invoked)
    }

    @MainActor
    func testFindWrapReplaceAndSaveOneRevision() throws {
        _ = NSApplication.shared
        let entry = try fixture("a", "# 计划\n\n🐈 舟 舟 舟")
        let other = try fixture("b", "舟")
        let editor = JournalEditor()
        try editor.open(entry)
        editor.edit()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
                              styleMask: .titled, backing: .buffered, defer: false)
        let text = NSTextView()
        window.contentView = text
        text.allowsUndo = true
        text.string = editor.draft
        text.isEditable = true
        let find = PageSearch()
        find.textView = text
        find.open(replace: true)
        find.query = "舟"
        XCTAssertEqual(find.ranges.count, 3)
        find.step(-1)
        XCTAssertEqual(find.index, 2)
        find.step(1)
        XCTAssertEqual(find.index, 0)
        find.replacement = "小船"
        find.replace(all: false)
        XCTAssertTrue(text.string.hasSuffix("小船 舟 舟"))
        let undo = try XCTUnwrap(text.undoManager)
        XCTAssertTrue(undo.canUndo)
        undo.undo()
        XCTAssertEqual(text.string, editor.draft)
        find.update()
        find.replace(all: true)
        XCTAssertTrue(text.string.hasSuffix("小船 小船 小船"))
        undo.undo()
        XCTAssertEqual(text.string, editor.draft)
        find.update()
        find.replace(all: true)
        XCTAssertTrue(text.string.hasSuffix("小船 小船 小船"))
        editor.draft = text.string
        try editor.save()
        let fresh = try Entry(entry.original.deletingLastPathComponent())
        XCTAssertEqual(try fresh.revisions().count, 2)
        XCTAssertTrue(try fresh.read(raw: true).hasSuffix("舟 舟 舟"))
        XCTAssertTrue(try other.read().hasSuffix("舟"))
        text.string = try fresh.read(raw: true)
        text.isEditable = false
        find.update()
        find.replace(all: true)
        XCTAssertEqual(find.ranges.count, 3)
        XCTAssertEqual(text.string, try fresh.read(raw: true))
    }

    @MainActor
    func testFinderOpensInRecentAndKeepsExternalNotesOutOfLibrary() throws {
        guard NoteFolder.override != nil else { throw XCTSkip("需要隔离目录") }
        let folder = Entry.root.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let name = "今日 小记.MD"
        let local = folder.appending(path: name)
        let external = root.appending(path: name)
        try Data("内部".utf8).write(to: local)
        try Data("外部".utf8).write(to: external)
        let app = Recorder(modelIdleDelay: .zero)
        let id = folder.lastPathComponent + "/" + name
        let path = external.resolvingSymlinksInPath().path
        defer { app.library.forget(id); app.library.forget(path) }
        app.library.open()
        app.library.query = "没有结果"
        app.pendingURLs = [local]
        XCTAssertTrue(app.openPendingMarkdown())
        XCTAssertEqual(app.selected?.id, id)
        XCTAssertTrue(app.library.recentOnly)
        XCTAssertFalse(app.library.showing)
        XCTAssertTrue(app.library.query.isEmpty)
        XCTAssertTrue(app.canAppend)
        app.editor.edit()
        app.editor.draft = "内部已保存"
        app.pendingURLs = [external, local, external]
        XCTAssertTrue(app.openPendingMarkdown())
        XCTAssertEqual(try String(contentsOf: local, encoding: .utf8), "内部已保存")
        XCTAssertEqual(app.editor.displayedText, "外部")
        XCTAssertFalse(app.canAppend)
        XCTAssertEqual(app.library.visible(app.entries).prefix(2).map(\.id), [path, id])
        XCTAssertEqual(NoteDirectory.parent(of: app.selected), "")
        XCTAssertFalse(app.canTrash(try XCTUnwrap(app.selected)))
        app.library.recentOnly = false
        XCTAssertFalse(app.library.visible(app.entries).contains { $0.isExternal })
        app.editor.edit()
        app.editor.draft = "外部已保存"
        XCTAssertTrue(app.saveEdits())
        XCTAssertEqual(try String(contentsOf: external, encoding: .utf8), "外部已保存")
        let reopened = Recorder(modelIdleDelay: .zero)
        XCTAssertTrue(reopened.library.recentOnly)
        XCTAssertEqual(reopened.selected?.id, path)
        XCTAssertEqual(reopened.editor.displayedText, "外部已保存")
        XCTAssertEqual(reopened.entries.filter { $0.id == path }.count, 1)
        XCTAssertEqual(try Entry.list().filter { $0.original.lastPathComponent == name }.map(\.id), [id])
        try FileManager.default.removeItem(at: external)
        reopened.checkForUpdates()
        XCTAssertFalse(reopened.entries.contains { $0.id == path })
    }

    @MainActor
    func testFinderDoesNotMakeRecordingOriginalWritable() throws {
        let recording = try fixture("recording", "原始录音")
        let file = try Entry.openedMarkdown(recording.original)
        let editor = JournalEditor()
        try editor.open(file)
        XCTAssertTrue(editor.displayedText?.contains("原始录音") == true)
        editor.edit()
        XCTAssertFalse(editor.editing)
        XCTAssertThrowsError(try file.revise("覆盖", basedOn: file.document().base))
    }

    @MainActor
    func testFinderDefersUntilSafeAndRejectsUnreadableRequests() throws {
        guard NoteFolder.override != nil else { throw XCTSkip("需要隔离目录") }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let first = root.appending(path: "first.md")
        let second = root.appending(path: "second.markdown")
        let bad = root.appending(path: "invalid.md")
        try Data("第一篇".utf8).write(to: first)
        try Data("第二篇".utf8).write(to: second)
        try Data([0xff]).write(to: bad)
        let app = Recorder(modelIdleDelay: .zero)
        defer { for url in [first, second] { app.library.forget(url.resolvingSymlinksInPath().path) } }
        app.state = .recording
        app.pendingURLs = [first]
        XCTAssertFalse(app.openPendingMarkdown())
        app.state = .paused
        XCTAssertTrue(app.openPendingMarkdown())
        app.state = .idle
        app.editor.edit()
        app.editor.draft = "保留草稿"
        try Data("其他应用修改".utf8).write(to: first)
        app.pendingURLs = [second]
        XCTAssertFalse(app.openPendingMarkdown())
        XCTAssertEqual(app.pendingURLs, [second])
        XCTAssertEqual(app.editor.draft, "保留草稿")
        XCTAssertNotNil(app.editor.saveError)
        app.discardFailedEdits()
        XCTAssertTrue(app.openPendingMarkdown())
        XCTAssertEqual(app.editor.displayedText, "第二篇")
        try Data("刷新".utf8).write(to: second)
        app.pendingURLs = [second]
        XCTAssertTrue(app.openPendingMarkdown())
        XCTAssertEqual(app.editor.displayedText, "刷新")
        let ids = app.library.recentIDs
        app.pendingURLs = [bad, root, URL(string: "https://example.org/remote.md")!]
        XCTAssertFalse(app.openPendingMarkdown())
        XCTAssertEqual(app.library.recentIDs, ids)
        XCTAssertEqual(app.editor.displayedText, "刷新")
        XCTAssertTrue(app.pendingURLs.isEmpty)
    }

    @MainActor
    func testRecentOrderPersistsAndStaysWithinFolder() throws {
        let a = try fixture("A", "甲")
        let b = try fixture("B", "乙")
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let search = LibrarySearch(defaults: defaults, root: root)
        search.toggle(a.id)
        for entry in [b,a,b] { search.opened(entry.id) }
        let reopened = LibrarySearch(defaults: defaults, root: root)
        XCTAssertEqual(reopened.visible([a,b]).map(\.id), ["A","B"])
        reopened.recentOnly = true
        XCTAssertEqual(reopened.visible([a,b]).map(\.id), ["B","A"])
        XCTAssertEqual(reopened.visible([a]).map(\.id), ["A"])
        reopened.useFolder(root.appending(path: "elsewhere"))
        XCTAssertTrue(reopened.recentIDs.isEmpty)
        XCTAssertTrue(reopened.pinned.isEmpty)
        reopened.useFolder(root)
        XCTAssertEqual(reopened.recentIDs, ["B","A"])
    }

    @MainActor
    func testNoteSortingAndRecentIndependence() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = LibrarySearch(defaults: defaults, root: root)
        let folder = root.appending(path: "A")
        try Entry.files.createDirectory(at: folder, withIntermediateDirectories: true)
        let names = ["A/笔记10.md", "A/笔记2.md", "A/笔记1.md"]
        for (i, name) in names.enumerated() {
            let file = root.appending(path: name)
            try Data("# 同一标题".utf8).write(to: file)
            let created = Date(timeIntervalSince1970: TimeInterval(1000 + i * 10))
            let modified = Date(timeIntervalSince1970: TimeInterval(3000 - i * 10))
            try Entry.files.setAttributes([.creationDate: created, .modificationDate: modified], ofItemAtPath: file.path)
        }
        let entries = try Entry.list(in: root)
        let order = { library.visible(entries).map(\.id) }
        XCTAssertEqual(library.noteSort, .modified)
        XCTAssertEqual(library.noteDirection, .descending)
        XCTAssertEqual(order(), names)
        library.noteDirection = .ascending
        XCTAssertEqual(order(), names.reversed())
        library.noteSort = .created
        XCTAssertEqual(order(), names)
        library.noteDirection = .descending
        XCTAssertEqual(order(), names.reversed())
        library.noteSort = .filename
        XCTAssertEqual(order(), names)
        library.noteDirection = .ascending
        XCTAssertEqual(order(), names.reversed())
        library.toggle(names[0])
        XCTAssertEqual(order(), [names[0], names[2], names[1]])
        library.foldersEnabled = false
        XCTAssertEqual(order(), [names[0], names[2], names[1]])
        let restored = LibrarySearch(defaults: defaults, root: root)
        XCTAssertEqual(restored.noteSort, .filename)
        XCTAssertEqual(restored.noteDirection, .ascending)
        for id in names { library.opened(id) }
        library.recentOnly = true
        XCTAssertEqual(order(), names.reversed())
        library.noteSort = .modified
        library.noteDirection = .descending
        XCTAssertEqual(order(), names.reversed())
        library.recentOnly = false
        library.toggle(names[0])
        let edited = try XCTUnwrap(entries.first { $0.id == names[2] })
        try edited.revise("新的内容", basedOn: edited.document().base)
        XCTAssertEqual(library.visible(try Entry.list(in: root)).first?.id, edited.id)

        let recording = try fixture("录音", "第一稿")
        try recording.revise("第二稿", basedOn: recording.document().base)
        let saved = try Entry(root.appending(path: "录音"))
        let revisionDate = Date(timeIntervalSince1970: 5000)
        try Entry.files.setAttributes([.modificationDate: revisionDate], ofItemAtPath: XCTUnwrap(saved.current).path)
        let reopened = try Entry(root.appending(path: "录音"))
        XCTAssertEqual(reopened.modifiedAt, revisionDate)
        XCTAssertEqual(reopened.createdAt, recording.createdAt)
    }

    func testScanMarkdownAndIgnoreFoldersWithoutDuplicatingRecording() throws {
        let entry = try fixture("A", "甲")
        let dir = root.appending(path: "projects")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let plain = dir.appending(path: "笔记.md")
        try Data("之前".utf8).write(to: plain)
        try FileManager.default.createSymbolicLink(at: dir.appending(path:"link"), withDestinationURL: root)
        let items = try Entry.list(in: root, ignoring: [])
        XCTAssertEqual(Set(items.map(\.id)), ["A","projects/笔记.md"])
        let md = try XCTUnwrap(items.first { $0.status == "markdown" })
        let doc = try md.document()
        let yaml = "---\ntags: [A]\n---\n\n这是一篇笔记。"
        let page = JournalPage(markdown: yaml, started: md.started, standalone: true)
        XCTAssertEqual(page.markdown(for: page.text + "修改"), yaml + "修改")
        try md.revise("之后", basedOn: doc.base, expected: doc.text)
        XCTAssertEqual(try String(contentsOf: plain, encoding: .utf8), "之后")
        XCTAssertThrowsError(try md.revise("迟到的修改", basedOn: doc.base, expected: doc.text))
        let open = try Entry.list(in: root)
        XCTAssertEqual(open.count, 2)
        let versions = try XCTUnwrap(open.first { $0.status == "markdown" }).revisions()
        XCTAssertEqual(try versions.map { try $0.read() }, ["之前","之后"])
        XCTAssertEqual(try Entry.list(in: root, ignoring: ["projects"]).map(\.id), [entry.id])
        XCTAssertEqual(try String(contentsOf: plain, encoding: .utf8), "之后")
    }

    @MainActor
    func testFolderTreePreferencePreservesCollapsedFoldersAndFlatSelection() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = LibrarySearch(defaults: defaults, root: root)
        XCTAssertTrue(library.foldersEnabled)
        let old = try fixture("Z/older", "旧笔记")
        let new = try fixture("A/newer", "新笔记")
        try "2026年9月1日 星期二 16:00:00".write(to: old.original.deletingLastPathComponent().appending(path: "started"),
                                             atomically: true, encoding: .utf8)
        library.noteSort = .created
        let entries = try Entry.list(in: root)
        library.toggleFolder("A")
        library.browse("Z")
        XCTAssertEqual(library.visible(entries).map(\.id), ["Z/older"])
        library.foldersEnabled = false
        XCTAssertNil(library.creationDirectory)
        XCTAssertFalse(library.browsing)
        XCTAssertFalse(LibrarySearch(defaults: defaults, root: root).foldersEnabled)
        XCTAssertEqual(library.outline(entries).map(\.id), ["A/newer", "Z/older"])
        XCTAssertTrue(library.outline(entries).allSatisfy { $0.depth == 0 && $0.entry != nil })
        library.toggle("Z/older")
        XCTAssertEqual(library.visible(entries).first?.id, "Z/older")
        library.opened("A/" + new.id)
        library.reveal("A/newer")
        library.recentOnly = true
        XCTAssertEqual(library.visible(entries).map(\.id), ["A/newer"])
        library.recentOnly = false
        library.foldersEnabled = true
        let restored = LibrarySearch(defaults: defaults, root: root)
        XCTAssertTrue(restored.foldersEnabled)
        XCTAssertEqual(restored.collapsed, ["A"])
        XCTAssertEqual(restored.visible(entries).map(\.id), ["Z/older"])
        restored.query = "新笔记"
        restored.hits = ["A/newer"]
        XCTAssertEqual(restored.visible(entries).map(\.id), ["A/newer"])
    }

    @MainActor
    func testSidebarNewFolderScopesNotesAndRejectsUnsafePaths() throws {
        try Entry.files.createDirectory(at: root, withIntermediateDirectories: true)
        let path = try NoteDirectory.create("  散步  ", under: "", in: root)
        XCTAssertEqual(path, "散步")
        XCTAssertEqual(try Entry.list(in: root).count, 0)
        XCTAssertThrowsError(try NoteDirectory.create("散步", under: "", in: root))
        let child = try NoteDirectory.create("沿河", under: path, in: root)
        let id = try JournalOutput.createNote(beside: nil, directory: child, in: root, template: "")
        XCTAssertTrue(id.hasPrefix("散步/沿河/"))
        let recording = try Entry.create(at: Date(), in: root, template: "")
        try recording.saveBlankNote()
        try Entry.files.createSymbolicLink(at: root.appending(path: "link"), withDestinationURL: root)
        for name in [" ", ".", "..", ".hidden", "/tmp", "a/b", "a\\b", "node_modules"] {
            XCTAssertThrowsError(try NoteDirectory.create(name, under: "", in: root))
        }
        for path in ["../", "link", recording.id] {
            XCTAssertThrowsError(try NoteDirectory.create("invalid", under: path, in: root))
        }
        let library = LibrarySearch(root: root)
        let empty = try NoteDirectory.create("空目录", under: path, in: root)
        let entries = try Entry.list(in: root, onFolder: { library.folders.append($0) })
        XCTAssertEqual(Set(library.folders), [path, child, empty])
        library.browse(child)
        XCTAssertEqual(library.visible(entries).map(\.id), [id, recording.id])
        XCTAssertEqual(library.outline(entries).first { $0.id == id }?.depth, 2)
        library.toggleFolder(path)
        XCTAssertEqual(library.visible(entries).map(\.id), [recording.id])
        XCTAssertTrue(LibrarySearch(root: root).collapsed.contains(path))
        library.opened(id)
        library.recentOnly = true
        XCTAssertEqual(library.visible(entries).map(\.id), [id])
        library.recentOnly = false
        library.query = "沿河"
        library.hits = [id]
        XCTAssertEqual(library.outline(entries).map(\.id), [id])
        library.close()
        library.toggleFolder(path)
        XCTAssertEqual(library.visible(entries).count, 2)
    }

    @MainActor
    func testHeadlineSearchBeforeFullText() async throws {
        try Entry.files.createDirectory(at: root, withIntermediateDirectories: true)
        var entries = [Entry]()
        for i in 0..<200 {
            let file = root.appending(path: "note-\(i).md")
            let title = i == 199 ? "标题命中" : "普通笔记"
            let body = i == 32 ? String(repeating: "正文", count: 200) + "仅在全文中命中" : "正文"
            try Data("# \(title)\n\n\(body)".utf8).write(to: file)
            entries.append(try Entry(markdown: file, relativeID: file.lastPathComponent))
        }
        let previews = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, JournalPreview($0)) })
        let early = LibrarySearch.headlines("命中", in: entries, previews: previews)
        XCTAssertEqual(early, ["note-199.md"])
        let full = await LibrarySearch.matches("命中", in: entries)
        XCTAssertEqual(early.union(full).count, 2)
    }

    @MainActor
    func testCopyOutsideAndBatchMove() throws {
        guard NoteFolder.override != nil else { throw XCTSkip("需要隔离目录") }
        try Entry.files.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "外部.md")
        try Data("# 原文\n\n文字".utf8).write(to: file)
        let external = try Entry.openedMarkdown(file)
        let box = UUID().uuidString
        let directory = Entry.root.appending(path: box)
        let target = directory.appending(path: "子目录/目标")
        try Entry.files.createDirectory(at: target, withIntermediateDirectories: true)
        defer { try? Entry.files.removeItem(at: directory) }
        XCTAssertEqual(try JournalOutput.duplicate(external, in: directory), "外部.md")
        XCTAssertEqual(try JournalOutput.duplicate(external, in: directory), "外部-2.md")
        XCTAssertEqual(try Data(contentsOf: file), Data("# 原文\n\n文字".utf8))
        try Data("冲突".utf8).write(to: target.appending(path: "外部.md"))
        let recorder = Recorder(modelIdleDelay: .zero)
        recorder.library.recentOnly = false
        recorder.library.foldersEnabled = true
        recorder.batchMove([box + "/外部.md",box + "/外部-2.md"], to: box + "/子目录/目标")
        XCTAssertTrue(recorder.message.contains("外部.md"))
        XCTAssertTrue(Entry.files.fileExists(atPath: target.appending(path: "外部-2.md").path))
        XCTAssertEqual(try String(contentsOf: target.appending(path: "外部.md"), encoding: .utf8), "冲突")
        recorder.liftFolder(box + "/子目录/目标")
        XCTAssertTrue(Entry.files.fileExists(atPath: directory.appending(path: "目标/外部-2.md").path))
    }

    @MainActor
    func testCheckpointHistoryAndExternalConflict() throws {
        let entry = try fixture("checkpoint", "开始")
        let editor = JournalEditor()
        try editor.open(entry)
        editor.edit()
        editor.draft = "第一次"
        try editor.save(keepEditing: true)
        XCTAssertTrue(editor.editing)
        XCTAssertFalse(editor.dirty)
        editor.draft = "第二次"
        try editor.save(keepEditing: true)
        let current = try Entry(entry.original.deletingLastPathComponent())
        XCTAssertEqual(try current.revisions().count, 2)
        XCTAssertTrue(try current.read().contains("第二次"))
        editor.draft = "第三次"
        try Data("外部修改".utf8).write(to: try XCTUnwrap(current.current))
        XCTAssertTrue(editor.changedOnDisk(current))
        XCTAssertThrowsError(try editor.save(keepEditing: true))
        XCTAssertEqual(editor.draft, "第三次")
        XCTAssertEqual(try current.read(), "外部修改")
    }

    @MainActor
    func testDocumentPreviewAndSharedPictureMove() throws {
        guard NoteFolder.override != nil else { throw XCTSkip("需要隔离目录") }
        let box = UUID().uuidString
        let folder = Entry.root.appending(path: box)
        let destination = folder.appending(path: "归档")
        try Entry.files.createDirectory(at: destination, withIntermediateDirectories: true)
        defer { try? Entry.files.removeItem(at: folder) }
        let file = folder.appending(path: "capture-123.md")
        let picture = "![封面](图%201.png)"
        let source = "---\nsource: example\n---\n\n## 原文\n\n\(picture)\n\n# 真实文章标题\n\n正文词语"
        let image = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        let data = try XCTUnwrap(image.representation(using: .png, properties: [:]))
        try data.write(to: folder.appending(path: "图 1.png"))
        try data.write(to: destination.appending(path: "图 1.png"))
        try Data(source.utf8).write(to: file)
        let shared = folder.appending(path: "另一本.md")
        try Data(source.utf8).write(to: shared)
        let entry = try Entry(markdown: file, relativeID: box + "/capture-123.md")
        XCTAssertEqual(JournalPreview(entry).title, "真实文章标题")
        XCTAssertEqual(JournalPreview(entry).detail, "正文词语")
        XCTAssertFalse(JournalPreview(entry).hasRecording)
        let recorded = folder.appending(path: "recorded.md")
        try (source + String(repeating: "字", count: 3000) + "\n\n" + AudioReference.recording)
            .write(to: recorded, atomically: true, encoding: .utf8)
        XCTAssertTrue(JournalPreview(try Entry.openedMarkdown(recorded)).hasRecording)
        try Entry.files.removeItem(at: recorded)
        XCTAssertFalse(JournalPreview(entry).hasRecording)
        let base = try entry.document()
        try entry.revise(source + "新稿", basedOn: base.base)
        let id = try NoteTarget(entry).move(to: box + "/归档")
        let moved = try Entry(markdown: Entry.root.appending(path: id), relativeID: id)
        let versions = try moved.revisions()
        for version in versions {
            let line = try XCTUnwrap(try version.read().components(separatedBy: "\n").first { $0.hasPrefix("![") })
            XCTAssertNotNil(ManuscriptBlocks.decode(line, file: version.id))
            XCTAssertTrue(line.contains("../"))
        }
        try moved.revise(versions[0].read(), basedOn: versions[1], restoring: true, source: versions[0].id)
        XCTAssertEqual(try moved.read(), source.replacingOccurrences(of: "图%201.png", with: "../图%201.png"))
        XCTAssertNotNil(ManuscriptBlocks.decode(picture, file: shared))
        let outside = root.appending(path: "outside.png")
        try Entry.files.createDirectory(at: root, withIntermediateDirectories: true)
        try data.write(to: outside)
        let link = folder.appending(path: "escape.png")
        try Entry.files.createSymbolicLink(at: link, withDestinationURL: outside)
        XCTAssertNil(ManuscriptBlocks.decode("![图](escape.png)", file: shared))
        XCTAssertEqual(try Data(contentsOf: shared), Data(source.utf8))
        XCTAssertThrowsError(try NoteTarget(moved).move(to: box, filename: "另一本.md"))
        XCTAssertEqual(try Data(contentsOf: shared), Data(source.utf8))
        try Entry.files.createDirectory(at: root, withIntermediateDirectories: true)
        let exported = root.appending(path: "导出.md")
        try JournalOutput.writeExport(moved.read(), from: moved.original, to: exported)
        let line = try XCTUnwrap(try String(contentsOf: exported, encoding: .utf8)
            .components(separatedBy: "\n").first { $0.hasPrefix("![") })
        XCTAssertNotNil(ManuscriptBlocks.decode(line, file: exported))
        XCTAssertNil(ManuscriptBlocks.decode("![图](../图%201.png)", file: exported))
        let renamed = try NoteTarget(moved).move(to: box, filename: "手动名称.md")
        let named = try Entry(markdown: Entry.root.appending(path: renamed), relativeID: renamed)
        XCTAssertEqual(JournalPreview(named).title, "手动名称")
    }

    @MainActor
    func testMoveNoteSavesAndRelocatesHistoryWithoutOverwriting() throws {
        guard NoteFolder.override != nil else { throw XCTSkip("需要隔离目录") }
        let box = UUID().uuidString
        let folder = Entry.root.appending(path: box)
        let target = folder.appending(path: "甲/乙")
        try Entry.files.createDirectory(at: target, withIntermediateDirectories: true)
        defer { try? Entry.files.removeItem(at: folder) }
        let file = folder.appending(path: "日常.md")
        let sound = folder.appending(path: "两 段.wav")
        try Data("voice".utf8).write(to: sound)
        try Data("![录音](两%20段.wav)\n\n旧稿".utf8).write(to: file)
        let recorder = Recorder(modelIdleDelay: .zero)
        let id = box + "/日常.md"
        let newID = box + "/甲/乙/日常.md"
        recorder.select(id)
        recorder.library.toggle(id)
        recorder.library.toggleFolder(box + "/甲/乙")
        recorder.editor.edit()
        recorder.editor.draft += "新内容"
        recorder.moveNote(id, to: box + "/甲/乙")
        XCTAssertEqual(recorder.selected?.id, newID, recorder.message)
        XCTAssertEqual(recorder.library.recentIDs.first, newID)
        XCTAssertFalse(recorder.library.recentIDs.contains(id))
        XCTAssertTrue(recorder.library.pinned.contains(newID))
        XCTAssertFalse(recorder.library.collapsed.contains(box + "/甲/乙"))
        XCTAssertFalse(Entry.files.fileExists(atPath: file.path))
        let moved = try XCTUnwrap(recorder.selected)
        XCTAssertTrue(try moved.read().contains("新内容"))
        let versions = try moved.revisions()
        XCTAssertEqual(versions.count, 2)
        for version in versions {
            XCTAssertEqual(try AudioReference(version.read())?.resolve(from: version.id, in: Entry.root)?.path, sound.path)
        }
        try Data("别的笔记".utf8).write(to: file)
        recorder.moveNote(newID, to: box)
        XCTAssertFalse(recorder.message.isEmpty)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "别的笔记")
        XCTAssertEqual(recorder.selected?.id, newID)
        XCTAssertEqual(try moved.revisions().first?.read(), try versions.first?.read())
        try Entry.files.removeItem(at: file)
        let oldHistory = folder.appending(path: ".soundcanvas-history/日常.md")
        try Entry.files.createDirectory(at: oldHistory, withIntermediateDirectories: true)
        recorder.moveNote(newID, to: box)
        XCTAssertEqual(recorder.selected?.id, newID)
        XCTAssertFalse(Entry.files.fileExists(atPath: file.path))
        try Entry.files.removeItem(at: oldHistory)
        recorder.moveNote(newID, to: box)
        XCTAssertEqual(recorder.selected?.id, id)
        XCTAssertEqual(try recorder.selected?.revisions().count, 2)
        XCTAssertTrue(try recorder.selected?.read().contains("新内容") == true)
    }

    @MainActor
    func testMoveRecordingBundlePreservesAudioAndRejectsUnsafeDestinations() throws {
        guard NoteFolder.override != nil else { throw XCTSkip("需要隔离目录") }
        let box = UUID().uuidString
        let folder = Entry.root.appending(path: box)
        try Entry.files.createDirectory(at: folder.appending(path: "归档"), withIntermediateDirectories: true)
        defer { try? Entry.files.removeItem(at: folder) }
        let note = try Entry.create(at: Date(), in: folder, template: "")
        try Data("voice".utf8).write(to: note.audio)
        try Data((AudioReference.recording + "\n\n文字").utf8).write(to: note.original)
        try Entry.files.createSymbolicLink(at: folder.appending(path: "link"), withDestinationURL: folder)
        let recorder = Recorder(modelIdleDelay: .zero)
        let id = box + "/" + note.id
        let entry = try XCTUnwrap(recorder.entries.first { $0.id == id })
        let source = try NoteTarget(entry)
        for path in [box + "/..", id, box + "/link", box + "/缺失"] {
            XCTAssertThrowsError(try source.move(to: path))
        }
        let lock = try entry.lock(recording: true)
        XCTAssertThrowsError(try source.move(to: box + "/归档"))
        try lock.close()
        recorder.select(id)
        recorder.moveNote(id, to: box + "/归档")
        let moved = try XCTUnwrap(recorder.selected)
        XCTAssertEqual(moved.id, box + "/归档/" + note.id, recorder.message)
        XCTAssertEqual(try Data(contentsOf: moved.audio), Data("voice".utf8))
        XCTAssertEqual(try AudioReference(moved.read())?.resolve(from: moved.original, in: Entry.root)?.path, moved.audio.path)
        XCTAssertFalse(recorder.library.folders.contains(moved.id))
    }

    func testSidebarNewNoteCreatesUniqueSiblingOutsideRecording() throws {
        let folder = root.appending(path: "计划")
        try Entry.files.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try Entry.create(at: Date(), in: folder, template: "").saveBlankNote()
        let recording = try XCTUnwrap(Entry.list(in: root).first)
        let key = "counter:" + root.standardizedFileURL.path
        defer { NoteFolder.defaults.removeObject(forKey: key) }
        let first = try JournalOutput.createNote(beside: recording, in: root, template: "新笔记")
        XCTAssertEqual(first, "计划/新笔记.md")
        let note = try XCTUnwrap(Entry.list(in: root).first { $0.id == first })
        XCTAssertEqual(try note.read(), "# 新笔记\n\n")
        try Data("保留原文".utf8).write(to: note.original)
        let second = try JournalOutput.createNote(beside: note, in: root, template: "新笔记")
        XCTAssertEqual(second, "计划/新笔记-1.md")
        let duplicate = try XCTUnwrap(Entry.list(in: root).first { $0.id == second })
        XCTAssertEqual(try duplicate.read(), "# 新笔记\n\n")
        XCTAssertEqual(JournalPreview(duplicate).title, "新笔记")
        let third = try JournalOutput.createNote(beside: note, in: root, template: "新笔记")
        XCTAssertEqual(third, "计划/新笔记-2.md")
        let thirdNote = try XCTUnwrap(Entry.list(in: root).first { $0.id == third })
        XCTAssertEqual(try thirdNote.read(), "# 新笔记\n\n")
        XCTAssertEqual(try note.read(), "保留原文")
        let safe = try JournalOutput.createNote(beside: nil, in: root, template: "../复盘-{counter}")
        XCTAssertFalse(safe.contains("/"))
        XCTAssertTrue(safe.hasSuffix("复盘-4.md"))
        XCTAssertEqual(try Entry.list(in: root).filter { $0.status == "markdown" }.count, 4)
    }

    @MainActor
    func testSidebarNewNoteSavesDraftClearsSearchAndPreservesPause() throws {
        guard NoteFolder.override != nil else { throw XCTSkip("需要隔离目录") }
        let folder = Entry.root.appending(path: UUID().uuidString)
        try Entry.files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? Entry.files.removeItem(at: folder) }
        let active = folder.appending(path: "原稿.md")
        try Data("之前".utf8).write(to: active)
        let recorder = Recorder(modelIdleDelay: .zero)
        recorder.select(folder.lastPathComponent + "/原稿.md")
        recorder.library.open()
        recorder.library.query = "之前"
        recorder.editor.edit()
        recorder.editor.draft = "之后"
        recorder.state = .paused
        let id = try XCTUnwrap(recorder.newNote())
        XCTAssertEqual(try String(contentsOf: active, encoding: .utf8), "之后")
        XCTAssertEqual(recorder.state, .paused)
        XCTAssertNil(recorder.prompt)
        XCTAssertEqual(recorder.library.recentIDs.first, id)
        XCTAssertFalse(recorder.library.showing)
        XCTAssertTrue(recorder.library.query.isEmpty)
        XCTAssertTrue(recorder.editor.editing)
        XCTAssertEqual(recorder.selected?.status, "markdown")
        XCTAssertTrue(recorder.editor.attachments.isEmpty)
        recorder.editor.draft = "# 清单\n\n步行"
        XCTAssertTrue(recorder.saveEdits())
        XCTAssertEqual(JournalPreview(try XCTUnwrap(recorder.selected)).title, "清单")
        recorder.editor.edit()
        recorder.editor.draft += "修改"
        try Data("外部修改".utf8).write(to: try XCTUnwrap(recorder.selected).original)
        XCTAssertNil(recorder.newNote())
        XCTAssertEqual(recorder.selected?.id, id)
        XCTAssertTrue(recorder.editor.dirty)
        XCTAssertEqual(try Entry.list(in: folder).count, 2)
    }

    func testTemplateSupportsScratchTags() {
        let date = Date(timeIntervalSince1970: 1700000000)
        let name = NoteFolder.name("{timestamp}-{counter}-{date}-{time}-{year}-{month}-{day}-{monthName}-{monthShort}-{weekday}-{weekdayShort}-{dayOrdinal}", at: date, counter: 4)
        XCTAssertTrue(name.hasPrefix("1700000000-4-2023-11-"))
        XCTAssertFalse(name.contains("{"))
    }
}

extension JournalToolsTests {
    @MainActor
    func testPendingRecordingWithNoMarkdownCannotMoveWhileLocked() throws {
        guard NoteFolder.override != nil else { throw XCTSkip("需要隔离目录") }
        let folder = Entry.root.appending(path: UUID().uuidString)
        try Entry.files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? Entry.files.removeItem(at: folder) }
        let note = try Entry.create(at: Date(), in: folder)
        try Data("pending".utf8).write(to: note.audio)
        let recorder = Recorder(modelIdleDelay: .zero)
        let pending = try XCTUnwrap(recorder.entries.first { $0.id.hasSuffix(note.id) })
        recorder.select(pending.id)
        XCTAssertNil(pending.current)
        recorder.requestRemoval(pending)
        let lock = try pending.lock(recording: true)
        recorder.confirmRemoval { _ in XCTFail("recording locked") }
        XCTAssertTrue(Entry.files.fileExists(atPath: pending.audio.path))
        XCTAssertFalse(recorder.message.isEmpty)
        try lock.close()
        recorder.requestRemoval(pending)
        let moved = folder.appending(path: ".removed")
        recorder.confirmRemoval { try Entry.files.moveItem(at: $0, to: moved) }
        XCTAssertEqual(try Data(contentsOf: moved.appending(path: "audio.wav")), Data("pending".utf8))
        XCTAssertNotEqual(recorder.selected?.id, pending.id)
    }

    @MainActor
    func testRenameFolderAndNotePreservesDraftHistorySelectionAndAudio() throws {
        guard NoteFolder.override != nil else { throw XCTSkip("需要隔离目录") }
        let box = UUID().uuidString
        let root = Entry.root.appending(path: box)
        let folder = root.appending(path: "原名/内层")
        try Entry.files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? Entry.files.removeItem(at: root) }
        try Data("录音".utf8).write(to: folder.appending(path: "a.wav"))
        try Data("![录音](a.wav)\n\n# 正文\n\n旧稿".utf8).write(to: folder.appending(path: "A.md"))
        try Data("其他".utf8).write(to: folder.appending(path: "B.md"))
        let recorder = Recorder(modelIdleDelay: .zero)
        let path = box + "/原名"
        let oldID = path + "/内层/A.md"
        recorder.select(oldID)
        recorder.library.toggle(path)
        recorder.library.toggle(oldID)
        recorder.library.toggleFolder(path + "/内层")
        recorder.editor.edit()
        recorder.editor.draft += "修改"
        let target = try XCTUnwrap(recorder.prepareRename(path, folder: true))
        XCTAssertFalse(recorder.editor.dirty)
        for value in ["", "../外部", ".隐藏", "node_modules"] {
            XCTAssertThrowsError(try recorder.rename(target, to: value))
        }
        try recorder.rename(target, to: "新名")
        let renamed = box + "/新名"
        let newID = renamed + "/内层/A.md"
        XCTAssertEqual(recorder.selected?.id, newID)
        XCTAssertEqual(recorder.library.creationDirectory, renamed)
        XCTAssertTrue(recorder.library.pinned.contains(renamed))
        XCTAssertTrue(recorder.library.collapsed.contains(renamed + "/内层"))
        XCTAssertFalse(recorder.library.folders.contains(path))
        recorder.library.recentOnly = true
        let beforeCaseChange = try XCTUnwrap(recorder.prepareRename(newID, folder: false))
        try recorder.rename(beforeCaseChange, to: "a")
        let changedCase = renamed + "/内层/a.md"
        XCTAssertEqual(recorder.selected?.id, changedCase)
        let note = try XCTUnwrap(recorder.prepareRename(changedCase, folder: false))
        for value in ["B", "../外部", ".隐藏", "目录/名称"] {
            XCTAssertThrowsError(try recorder.rename(note, to: value))
        }
        try recorder.rename(note, to: "  旅行.md ")
        let final = renamed + "/内层/旅行.md"
        let current = try XCTUnwrap(recorder.selected)
        XCTAssertEqual(current.id, final)
        XCTAssertEqual(recorder.editor.document?.id, final)
        XCTAssertEqual(JournalPreview(current).title, "旅行")
        XCTAssertEqual(try current.revisions().count, 2)
        XCTAssertTrue(try current.read().contains("旧稿修改"))
        XCTAssertTrue(try current.read().contains("# 正文"))
        XCTAssertEqual(try String(contentsOf: root.appending(path: "新名/内层/B.md"), encoding: .utf8), "其他")
        let reloaded = LibrarySearch()
        XCTAssertEqual(reloaded.recentIDs.first, final)
        XCTAssertTrue(reloaded.pinned.contains(final))
        XCTAssertFalse(reloaded.pinned.contains(oldID))
        XCTAssertFalse(reloaded.recentIDs.contains(newID))
        for revision in try current.revisions() {
            XCTAssertEqual(try AudioReference(revision.read())?.resolve(from: revision.id, in: Entry.root)?.path,
                           root.appending(path: "新名/内层/a.wav").path)
        }
    }

    @MainActor
    func testRenameRecordingPreservesSpokenTextAndIdentity() async throws {
        guard NoteFolder.override != nil else { throw XCTSkip("需要隔离目录") }
        let box = UUID().uuidString
        let folder = Entry.root.appending(path: box)
        try Entry.files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? Entry.files.removeItem(at: folder) }
        let recording = try Entry.create(at: Date(), in: folder, template: "")
        try Data("声波".utf8).write(to: recording.audio)
        let raw = "# " + recording.started + "\n\n" + AudioReference.recording + "\n\n第一句。第二句。"
        try Data(raw.utf8).write(to: recording.original)
        let id = box + "/" + recording.id
        let recorder = Recorder(modelIdleDelay: .zero)
        recorder.select(id)
        for name in ["旅行", "海边散步"] {
            let target = try XCTUnwrap(recorder.prepareRename(id, folder: false))
            try recorder.rename(target, to: name)
            let current = try XCTUnwrap(recorder.selected)
            XCTAssertEqual(current.id, id)
            XCTAssertEqual(current.audio.path, recording.audio.path)
            XCTAssertEqual(try current.read(raw: true), raw)
            XCTAssertEqual(JournalPreview(current).title, name)
        }
        let fresh = try Entry.list()
        let results = await LibrarySearch.matches("海边散步", in: fresh)
        XCTAssertTrue(results.contains(id))
        XCTAssertEqual(recorder.editor.attachments, [.available(recording.audio)])
    }

    @MainActor
    func testRenameRejectsReplacedTargetAndConflictingHistory() throws {
        guard NoteFolder.override != nil else { throw XCTSkip("需要隔离目录") }
        let box = UUID().uuidString
        let folder = Entry.root.appending(path: box)
        try Entry.files.createDirectory(at: folder.appending(path: ".soundcanvas-history/已有.md"), withIntermediateDirectories: true)
        defer { try? Entry.files.removeItem(at: folder) }
        let file = folder.appending(path: "旧.md")
        try Data("原文".utf8).write(to: file)
        let recorder = Recorder(modelIdleDelay: .zero)
        let target = try XCTUnwrap(recorder.prepareRename(box + "/旧.md", folder: false))
        XCTAssertThrowsError(try recorder.rename(target, to: "已有"))
        try Entry.files.moveItem(at: file, to: folder.appending(path: "其他.md"))
        try Data("替换".utf8).write(to: file)
        XCTAssertThrowsError(try recorder.rename(target, to: "新名"))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "替换")
    }

    @MainActor
    func testFolderMenuPinCopyCancelAndRemoveWholeSubtree() throws {
        guard NoteFolder.override != nil else { throw XCTSkip("需要隔离目录") }
        let box = UUID().uuidString
        let root = Entry.root.appending(path: box)
        let path = box + "/Z"
        let target = root.appending(path: "Z")
        let child = target.appending(path: "子目录")
        let other = root.appending(path: "Z2")
        defer { try? Entry.files.removeItem(at: root) }
        for folder in [child, other, root.appending(path: "A")] {
            try Entry.files.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try Data("旧稿".utf8).write(to: child.appending(path: "记录.md"))
        try Data("保留".utf8).write(to: other.appending(path: "其他.md"))
        try Data("附件".utf8).write(to: target.appending(path: ".hidden"))
        let recorder = Recorder(modelIdleDelay: .zero)
        let library = recorder.library
        let id = path + "/子目录/记录.md"
        recorder.select(id)
        library.toggle(path)
        library.toggle(id)
        library.toggleFolder(path + "/子目录")
        library.toggleFolder(path)
        let restored = LibrarySearch()
        restored.folders = library.folders
        let siblings = restored.outline(recorder.entries).filter { $0.depth == 1 && $0.id.hasPrefix(box + "/") }
        XCTAssertEqual(siblings.map(\.id), [path, box + "/A", box + "/Z2"])
        restored.toggle(path)
        XCTAssertFalse(restored.pinned.contains(path))
        restored.toggle(path)
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        XCTAssertTrue(try JournalOutput.copy(NoteDirectory.folderURL(path).path, to: clipboard))
        XCTAssertEqual(clipboard.string(forType: .string), target.path)
        recorder.editor.edit()
        recorder.editor.draft += "更新"
        recorder.requestFolderRemoval(path)
        XCTAssertEqual(recorder.removal?.id, path)
        XCTAssertFalse(recorder.editor.dirty)
        recorder.cancelRemoval()
        recorder.confirmRemoval { _ in XCTFail("cancelled") }
        recorder.requestFolderRemoval(path)
        recorder.confirmRemoval { _ in throw Failure("无法移动") }
        XCTAssertEqual(recorder.message, "无法移动")
        XCTAssertTrue(library.pinned.contains(path))
        XCTAssertEqual(recorder.selected?.id, id)
        let moved = root.appending(path: ".isolated")
        recorder.requestFolderRemoval(path)
        recorder.confirmRemoval { url in
            XCTAssertEqual(url.path, target.path)
            try Entry.files.moveItem(at: url, to: moved)
        }
        XCTAssertTrue(try String(contentsOf: moved.appending(path: "子目录/记录.md"), encoding: .utf8).contains("更新"))
        XCTAssertTrue(Entry.files.fileExists(atPath: moved.appending(path: ".hidden").path))
        XCTAssertTrue(Entry.files.fileExists(atPath: other.appending(path: "其他.md").path))
        XCTAssertNotEqual(recorder.selected?.id, id)
        XCTAssertFalse(recorder.entries.contains { $0.id == id })
        XCTAssertTrue(library.folders.contains(box + "/Z2"))
        XCTAssertFalse(library.folders.contains(path))
        XCTAssertFalse(library.folders.contains(path + "/子目录"))
        let reopened = LibrarySearch()
        XCTAssertFalse(reopened.recentIDs.contains(id))
        XCTAssertTrue(reopened.pinned.isDisjoint(with: [id, path]))
        XCTAssertTrue(reopened.collapsed.isDisjoint(with: [path, path + "/子目录"]))
    }

    @MainActor
    func testFolderRemovalRejectsRootLinksAndReplacedDirectories() throws {
        guard NoteFolder.override != nil else { throw XCTSkip("需要隔离目录") }
        let box = UUID().uuidString
        let root = Entry.root.appending(path: box)
        let target = root.appending(path: "Empty")
        try Entry.files.createDirectory(at: target, withIntermediateDirectories: true)
        defer { try? Entry.files.removeItem(at: root) }
        try Entry.files.createSymbolicLink(at: root.appending(path: "alias"), withDestinationURL: target)
        for path in ["", ".", "..", box + "/alias", box + "/..", "/tmp"] {
            XCTAssertThrowsError(try FolderTarget(path))
        }
        let recorder = Recorder(modelIdleDelay: .zero)
        let path = box + "/Empty"
        recorder.requestFolderRemoval(path)
        XCTAssertNotNil(recorder.removal)
        try Entry.files.moveItem(at: target, to: root.appending(path: "old"))
        try Entry.files.createDirectory(at: target, withIntermediateDirectories: false)
        recorder.confirmRemoval { _ in XCTFail("replacement") }
        XCTAssertFalse(recorder.message.isEmpty)
        XCTAssertTrue(recorder.library.folders.contains(path))
        recorder.requestFolderRemoval(path)
        recorder.confirmRemoval { try Entry.files.moveItem(at: $0, to: root.appending(path: ".moved")) }
        XCTAssertFalse(recorder.library.folders.contains(path))
    }

    @MainActor
    func testTrashMovesOnlyConfirmedNoteAndCommitsListChangesAfterSuccess() throws {
        guard NoteFolder.override != nil else { throw XCTSkip("需要隔离目录") }
        let folder = Entry.root.appending(path: UUID().uuidString)
        try Entry.files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? Entry.files.removeItem(at: folder) }
        let note = try Entry.create(at: Date(), in: folder)
        try Data("录音".utf8).write(to: note.audio)
        try Data("笔记".utf8).write(to: note.original)
        let extra = try Entry.createTake(at: Date(), for: note)
        try Data("追加".utf8).write(to: extra.audio)
        let file = folder.appending(path: "普通.md")
        try Data("正文".utf8).write(to: file)
        let recorder = Recorder(modelIdleDelay: .zero)
        let bundle = try XCTUnwrap(recorder.entries.first { $0.id.hasSuffix(note.id) })
        let loose = try XCTUnwrap(recorder.entries.first { $0.original.path == file.path })
        recorder.select(loose.id)
        recorder.select(bundle.id)
        recorder.library.recentOnly = true
        recorder.library.toggle(bundle.id)
        recorder.editor.edit()
        recorder.editor.draft += "修改"
        recorder.requestRemoval(bundle)
        XCTAssertNotNil(recorder.removal)
        XCTAssertFalse(recorder.editor.dirty)
        recorder.cancelRemoval()
        recorder.confirmRemoval { _ in XCTFail("cancelled") }
        recorder.requestRemoval(bundle)
        recorder.confirmRemoval { _ in throw Failure("受保护") }
        XCTAssertEqual(recorder.message, "受保护")
        XCTAssertTrue(recorder.library.pinned.contains(bundle.id))
        XCTAssertEqual(recorder.library.recentIDs.first, bundle.id)
        XCTAssertEqual(recorder.selected?.id, bundle.id)
        let moved = folder.appending(path: ".moved")
        recorder.requestRemoval(bundle)
        recorder.confirmRemoval { url in
            XCTAssertEqual(url.path, note.audio.deletingLastPathComponent().path)
            try Entry.files.moveItem(at: url, to: moved)
        }
        XCTAssertEqual(recorder.selected?.id, loose.id, recorder.message)
        XCTAssertFalse(recorder.library.recentIDs.contains(bundle.id))
        XCTAssertFalse(recorder.library.pinned.contains(bundle.id))
        XCTAssertFalse(recorder.entries.contains { $0.id == bundle.id })
        XCTAssertEqual(try Data(contentsOf: moved.appending(path:"audio.wav")), Data("录音".utf8))
        XCTAssertEqual(try Data(contentsOf: moved.appending(path:".soundcanvas-recordings/\(extra.id)/audio.wav")), Data("追加".utf8))
        XCTAssertTrue(try Entry(moved).read().contains("修改"))
        XCTAssertTrue(Entry.files.fileExists(atPath: file.path))
    }

    @MainActor
    func testTrashRejectsReplacementsAndMovesOnlyLooseMarkdown() throws {
        guard NoteFolder.override != nil else { throw XCTSkip("需要隔离目录") }
        let folder = Entry.root.appending(path: UUID().uuidString)
        try Entry.files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? Entry.files.removeItem(at: folder) }
        let file = folder.appending(path: "普通.md")
        let other = folder.appending(path: "旁边.md")
        let audio = folder.appending(path: "audio.wav")
        let old = folder.appending(path: ".old")
        try Data("![audio](audio.wav)".utf8).write(to: file)
        try Data("test".utf8).write(to: other)
        try Data("保留".utf8).write(to: audio)
        let recorder = Recorder(modelIdleDelay: .zero)
        let loose = try XCTUnwrap(recorder.entries.first { $0.original.path == file.path })
        let sibling = try XCTUnwrap(recorder.entries.first { $0.original.path == other.path })
        recorder.select(sibling.id)
        recorder.requestRemoval(loose)
        XCTAssertNotNil(recorder.removal)
        try Entry.files.moveItem(at: file, to: old)
        try Data("replacement".utf8).write(to: file)
        recorder.confirmRemoval { _ in XCTFail("replacement") }
        XCTAssertFalse(recorder.message.isEmpty)
        try Entry.files.removeItem(at: file)
        try Entry.files.createSymbolicLink(at: file, withDestinationURL: other)
        XCTAssertThrowsError(try NoteTarget(loose))
        try Entry.files.removeItem(at: file)
        try Entry.files.moveItem(at: old, to: file)
        recorder.requestRemoval(loose)
        recorder.confirmRemoval { url in
            XCTAssertEqual(url.path, file.path)
            try Entry.files.moveItem(at: url, to: old)
        }
        XCTAssertFalse(Entry.files.fileExists(atPath: file.path))
        XCTAssertEqual(recorder.selected?.id, sibling.id)
        XCTAssertEqual(try Data(contentsOf: audio), Data("保留".utf8))
    }
}
