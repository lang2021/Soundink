import AVFoundation
import SwiftUI
import WebKit
import XCTest
@testable import SoundCanvas

@MainActor
final class ReadingTests: XCTestCase {
    func testColumnDragAndReset() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let prefs = ReadingPreferences(defaults: defaults)
        for (value, expected) in [(479, 480), (592, 576), (750, 768), (1010, 1024), (1220, 1200)] {
            let (width, preset) = ColumnHandles.resolve(CGFloat(value), available: 1200)
            prefs.setWidth(preset, points: Int(width))
            XCTAssertEqual(ReadingPreferences(defaults: defaults).style.maxWidth, CGFloat(expected))
        }
        prefs.change("width", value: "normal")
        XCTAssertEqual(prefs.style.columnWidth, 720)
        XCTAssertEqual(ColumnHandles.resolve(770, available: 760).0, 760)
    }

    func testWaveformStylesUseMeasuredLevelsAtBothWidths() {
        for live in [false, true] {
            let size = CGSize(width: live ? 560 : 180, height: live ? 64 : 38)
            var levels = [CGFloat](repeating: 0, count: 160)
            for i in 64..<96 { levels[i] = 1 }
            for style in WaveformStyle.allCases {
                let path = style.path(levels: levels, size: size, live: live)
                XCTAssertTrue(CGRect(origin: .zero, size: size).contains(path.boundingRect))
                XCTAssertGreaterThan(path.boundingRect.height, size.height * 0.75)
                XCTAssertTrue(style.path(levels: [], size: size, live: live).isEmpty)
                let quiet = style.path(levels: [0, 0, 0], size: size, live: live)
                XCTAssertLessThan(quiet.boundingRect.height, 1)
            }
        }
    }

    func testPlaybackUsesWaveFileAndKeepsMarkdownSeparate() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let sound = folder.appending(path: "audio.wav")
        let markdown = folder.appending(path: "original.md")
        let original = Data("# 日记\n\nA test 🌊".utf8)
        try original.write(to: markdown)
        do {
            let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1))
            let file = try AVAudioFile(forWriting: sound, settings: format.settings)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32000))
            buffer.frameLength = 32000
            let channel = try XCTUnwrap(buffer.floatChannelData?[0])
            for i in 0..<32000 { channel[i] = i < 16000 ? 0 : 0.25 }
            try file.write(from: buffer)
        }
        let playback = RecordingPlayback()
        await playback.load(sound)
        XCTAssertFalse(playback.failed)
        XCTAssertEqual(playback.duration, 2, accuracy: 0.001)
        XCTAssertEqual(playback.levels.count, 320)
        XCTAssertEqual(playback.levels.first, 0)
        XCTAssertEqual(playback.levels.last, 1)
        playback.seek(to: 0.75)
        XCTAssertEqual(playback.position, 0.75)
        playback.seek(to: -10)
        XCTAssertEqual(playback.position, 0)
        playback.seek(to: 100)
        XCTAssertEqual(playback.position, playback.duration)
        playback.seek(to: .nan)
        XCTAssertEqual(playback.position, playback.duration)
        playback.stop()
        XCTAssertNil(playback.audio)
        XCTAssertEqual(playback.position, 0)
        XCTAssertEqual(playback.levels, [])
        await playback.load(folder.appending(path: "missing.wav"))
        XCTAssertNil(playback.audio)
        XCTAssertEqual(try Data(contentsOf: markdown), original)
    }

    func testPlaybackTimeUsesOneScaleForBothLabels() {
        XCTAssertEqual(RecordingPlayback.time(34.5, hours: false), "00:34")
        XCTAssertEqual(RecordingPlayback.time(83, hours: false), "01:23")
        XCTAssertEqual(RecordingPlayback.time(34, hours: true), "0:00:34")
        XCTAssertEqual(RecordingPlayback.time(3723.9, hours: true), "1:02:03")
    }

    func testOnlySizeMigratesAndPersists() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let legacy = Data(#"{"size":19,"zoom":70,"width":"wide","direction":"rtl","family":"serif"}"#.utf8)
        defaults.set(legacy, forKey: "manuscriptTypography")
        let prefs = ReadingPreferences(defaults: defaults)
        XCTAssertEqual(prefs.style, ReadingStyle(size: 19))
        prefs.setSize(10)
        XCTAssertEqual(prefs.style.size, 12)
        prefs.setSize(30)
        XCTAssertEqual(ReadingPreferences(defaults: defaults).style, ReadingStyle(size: 24))
        XCTAssertEqual(defaults.data(forKey: "manuscriptTypography"), legacy)
    }

    func testSpacingPersistsIndependentlyAndBoundsInvalidValues() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = ReadingPreferences(defaults: defaults)
        XCTAssertEqual(prefs.style.letterSpacing, 0)
        prefs.setSize(19)
        prefs.setLetterSpacing(1.5)
        XCTAssertEqual(ReadingPreferences(defaults: defaults).style, ReadingStyle(size: 19, letterSpacing: 1.5))
        prefs.setLetterSpacing(-2)
        XCTAssertEqual(prefs.style.letterSpacing, -1)
        prefs.setLetterSpacing(6)
        XCTAssertEqual(prefs.style.letterSpacing, 4)
        prefs.setLetterSpacing(.nan)
        XCTAssertEqual(ReadingPreferences(defaults: defaults).style, ReadingStyle(size: 19))
    }

    func testMixedFontsAndMissingFamily() async throws {
        _ = NSApplication.shared
        var style = ReadingStyle(family: .monospace, chinese: "missing-\(UUID())", direction: .rtl)
        let font = JournalFonts.base(style, size: 16, heading: false)
        let mixed = NSMutableAttributedString(string: "A中，B🌊", attributes: [.font: font])
        let range = NSRange(location: 0, length: mixed.length)
        func fontAt(_ index: Int) -> NSFont? { mixed.attribute(.font, at: index, effectiveRange: nil) as? NSFont }
        JournalFonts.applyChinese(to: mixed, range: range, style: style, size: 16, heading: false)
        XCTAssertEqual(fontAt(1), font)
        style.chinese = try XCTUnwrap(JournalFonts.chineseFamilies.first).name
        JournalFonts.applyChinese(to: mixed, range: range, style: style, size: 16, heading: false)
        XCTAssertNotEqual(fontAt(1), font)
        XCTAssertEqual(fontAt(1), fontAt(2))
        for i in [0, 3, 4] { XCTAssertEqual(fontAt(i), font) }
        XCTAssertEqual(JournalFonts.paragraph(style).baseWritingDirection, .rightToLeft)
        XCTAssertEqual(mixed.string, "A中，B🌊")
    }

    func testMarkdownActionsUseUTF16SelectionAndToggle() async {
        let s = "海🌊\n今日\n明日"
        let selection = (s as NSString).range(of: "今日\n明日")
        XCTAssertEqual(MarkdownAction.allCases.count, 19)
        for action in MarkdownAction.allCases {
            let change = action.edit(s, selection: selection)
            let edited = (s as NSString).replacingCharacters(in: change.range, with: change.text)
            XCTAssertTrue(edited.hasPrefix("海🌊\n"))
            XCTAssertLessThanOrEqual(NSMaxRange(change.selection), edited.utf16.count)
            if [.link, .image, .table, .rule].contains(action) { continue }
            XCTAssertTrue(MarkdownAction.active(in: edited, selection: change.selection).contains(action.rawValue))
            let revert = action.edit(edited, selection: change.selection)
            XCTAssertEqual((edited as NSString).replacingCharacters(in: revert.range, with: revert.text), s)
        }
        let spaced = "海风\n\n灯塔\n\n太阳"
        let list = MarkdownAction.ordered.edit(spaced, selection: NSRange(location: 0, length: spaced.utf16.count))
        XCTAssertEqual(list.text, "1. 海风\n\n2. 灯塔\n\n3. 太阳")
        XCTAssertEqual(MarkdownAction.ordered.edit(list.text, selection: list.selection).text, spaced)
        let page = JournalPage(markdown: "# 时间\n\n# 海风\n正文", started: "时间")
        XCTAssertEqual(page.markdown(for: "## 海风\n正文"), "# 时间\n\n## 海风\n正文")
        let table = MarkdownAction.table.edit("", selection: .init(), rows: 2, cols: 2)
        XCTAssertEqual(table.text, "| 列1 | 列2 |\n| --- | --- |\n|  |  |\n\n")
    }

    private func webView(in parent: NSView) -> WKWebView? {
        if let web = parent as? WKWebView { return web }
        for child in parent.subviews {
            if let web = webView(in: child) { return web }
        }
        return nil
    }

    func testCommandPaletteAndFocusMode() async throws {
        let notes = [("计划", "a.md")]
        XCTAssertEqual(CommandPalette.results(notes: notes, canEdit: true, query: "计划").first?.2, "a.md")
        XCTAssertEqual(CommandPalette.results(notes: notes, canEdit: true, query: "导出").first?.1, .export)
        XCTAssertTrue(CommandPalette.results(notes: notes, canEdit: false, query: "源码").isEmpty)
        XCTAssertEqual(CommandPalette.results(notes: notes, canEdit: false, query: "专注").first?.1, .focus)
        _ = NSApplication.shared
        let recorder = Recorder(modelIdleDelay: .zero)
        let host = NSHostingView(rootView: DiaryView(recorder: recorder, windowPinned: .constant(false)))
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 930, height: 660),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let width = recorder.reading.style.maxWidth
        recorder.actions.send(.focus)
        try await Task.sleep(for: .milliseconds(80))
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(recorder.reading.style.maxWidth, width)
        recorder.actions.send(.focus)
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(recorder.reading.style.maxWidth, width)
    }

    func testCodeToolbarLayoutCopyFeedbackAndLanguage() async throws {
        _ = NSApplication.shared
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_TEST_SIDEBAR"])
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "code.md")
        let source = "```swift\nlet title = \"北极星\"\n\tprint(title)\n```\n\n```custom-language\nvalue\n```"
        try source.write(to: file, atomically: true, encoding: .utf8)
        let entry = try Entry.openedMarkdown(file)
        let editor = JournalEditor(), find = PageSearch()
        try editor.open(entry, root: folder)
        let view = HybridEditor(resource: URL(fileURLWithPath: path).deletingLastPathComponent().appending(path: "Manuscript.html"),
            editor: editor, find: find, entry: entry.id, dark: false, reading: ReadingStyle(), liveWidth: nil,
            leave: {}, back: {}, fallback: { XCTFail("Unexpected fallback") })
        let window = NSWindow(contentRect: .init(x: 0,y: 0,width: 360,height: 500),styleMask: .borderless,backing: .buffered,defer: false)
        let host = NSHostingView(rootView: view)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let web = try XCTUnwrap(webView(in: host))
        for _ in 0..<100 {
            if try await web.evaluateJavaScript("document.querySelectorAll('.code-block').length === 2") as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(35))
        }
        let layout = try await web.evaluateJavaScript("""
            [...document.querySelectorAll('.code-block')].every(block => {
              const toolbar=block.querySelector('.code-options'), select=block.querySelector('select');
              const tools=toolbar.getBoundingClientRect(), box=block.getBoundingClientRect();
              return toolbar.role==='toolbar' && getComputedStyle(toolbar).position==='absolute' &&
                getComputedStyle(select).appearance==='none' && tools.left>=box.left && tools.right<=box.right &&
                !!block.querySelector('.code-copy svg') && !!block.querySelector('.code-copy').ariaLabel;
            }) && document.querySelectorAll('select')[1].value === 'custom-language'
            """)
        XCTAssertEqual(layout as? Bool, true)
        let board = NSPasteboard.general
        let saved = board.pasteboardItems?.map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type,$0) } }
        } ?? []
        defer {
            board.clearContents()
            board.writeObjects(saved.map { values in
                let item = NSPasteboardItem()
                for (type,data) in values { item.setData(data,forType:type) }
                return item
            })
        }
        board.clearContents()
        let pending = try await web.evaluateJavaScript("""
            (()=>{ const b=document.querySelector('.code-copy');b.click();return b.dataset.copied === undefined; })()
            """)
        XCTAssertEqual(pending as? Bool,true)
        for _ in 0..<100 {
            if try await web.evaluateJavaScript("document.querySelector('.code-copy').dataset.copied === 'true'") as? Bool == true { break }
            try await Task.sleep(for:.milliseconds(20))
        }
        XCTAssertEqual(board.string(forType:.string),"let title = \"北极星\"\n\tprint(title)")
        let acknowledged = try await web.evaluateJavaScript("document.querySelector('.code-copy').dataset.copied === 'true'")
        XCTAssertEqual(acknowledged as? Bool,true)
        _ = try await web.evaluateJavaScript("const select=document.querySelector('select');select.value='python';select.dispatchEvent(new Event('change',{bubbles:true}))")
        for _ in 0..<100 where !editor.draft.contains("```python") { try await Task.sleep(for:.milliseconds(20)) }
        XCTAssertTrue(editor.draft.contains("```python"))
        XCTAssertTrue(editor.draft.contains("print(title)"))
        XCTAssertEqual(try String(contentsOf:file,encoding:.utf8),source)
    }

    func testNativeNewNoteBodyCaretUsesSecondLine() {
        let text = ManuscriptTextView()
        text.string = "# 🌟 同一天的标题\n\n"
        text.setSelectedRange(NSRange(location: 2, length: 3))
        text.requestBodyFocus()
        XCTAssertEqual(text.selectedRange(), NSRange(location: "# 🌟 同一天的标题\n".utf16.count, length: 0))
    }

    func testNewTemplateNoteFocusesBodyBeforeFirstTyping() async throws {
        _ = NSApplication.shared
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_TEST_SIDEBAR"])
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "same-day-1.md")
        try "# 同一天的标题\n\n".write(to: file, atomically: true, encoding: .utf8)
        let editor = JournalEditor(), find = PageSearch()
        let entry = try Entry.openedMarkdown(file)
        try editor.open(entry, root: folder)
        let view = HybridEditor(resource: URL(fileURLWithPath: path).deletingLastPathComponent().appending(path: "Manuscript.html"),
            editor: editor, find: find, entry: entry.id, dark: false, reading: ReadingStyle(), liveWidth: nil,
            leave: {}, back: {}, fallback: { XCTFail("Unexpected fallback") })
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 700, height: 540),
                              styleMask: .borderless, backing: .buffered, defer: false)
        let host = NSHostingView(rootView: view)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let web = try XCTUnwrap(webView(in: host))
        // New-note focus can be requested before the bundled page finishes loading.
        find.rich?.focus(body: true)
        let condition = """
            (() => {
              const editor = document.querySelector('.ProseMirror')?.editor;
              return !!editor && editor.state.selection.empty &&
                editor.state.selection.$from.parent.type.name === 'paragraph' &&
                document.querySelector('h1')?.textContent === '同一天的标题';
            })()
            """
        var focused = false
        for _ in 0..<100 {
            if try await web.evaluateJavaScript(condition) as? Bool == true { focused = true; break }
            try await Task.sleep(for: .milliseconds(35))
        }
        XCTAssertTrue(focused)
        _ = try await web.evaluateJavaScript("document.querySelector('.ProseMirror').editor.commands.insertContent('正文第一句')")
        for _ in 0..<100 where !editor.draft.contains("正文第一句") { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(editor.draft, "# 同一天的标题\n\n正文第一句\n\n")
        XCTAssertEqual(JournalPreview(entry).title, "同一天的标题")
    }

    func testTableClipboardKeepsCellStructure() async throws {
        _ = NSApplication.shared
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_TEST_SIDEBAR"])
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "table.md")
        try "| A | B |\n| --- | --- |\n| Alpha | Beta |\n| Gamma | Delta |\n".write(to: file, atomically: true, encoding: .utf8)
        let editor = JournalEditor(), find = PageSearch()
        let entry = try Entry.openedMarkdown(file)
        try editor.open(entry, root: folder)
        let view = HybridEditor(resource: URL(fileURLWithPath: path).deletingLastPathComponent().appending(path: "Manuscript.html"),
            editor: editor, find: find, entry: entry.id, dark: false, reading: ReadingStyle(), liveWidth: nil,
            leave: {}, back: {}, fallback: { XCTFail("Unexpected fallback") })
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 700, height: 540),
                              styleMask: .borderless, backing: .buffered, defer: false)
        let host = NSHostingView(rootView: view)
        let container = NSView(frame: window.contentLayoutRect)
        host.frame = container.bounds
        container.addSubview(host)
        window.contentView = container
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let web = try XCTUnwrap(webView(in: host))
        for _ in 0..<100 {
            if try await web.evaluateJavaScript("!!document.querySelector('td')") as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(35))
        }
        let result = try await web.evaluateJavaScript("""
            (() => {
              const root = document.querySelector('.ProseMirror');
              const editor = root.editor;
              const positions = [];
              editor.state.doc.descendants((node,pos) => { if (node.type.name === 'tableCell') positions.push(pos); });
              editor.commands.setCellSelection({anchorCell:positions[0],headCell:positions[1]});
              const dt = new DataTransfer();
              root.dispatchEvent(new ClipboardEvent('copy',{clipboardData:dt,bubbles:true,cancelable:true}));
              const html = dt.getData('text/html');
              const text = dt.getData('text/plain');
              editor.commands.setCellSelection({anchorCell:positions[2],headCell:positions[3]});
              root.dispatchEvent(new ClipboardEvent('paste',{clipboardData:dt,bubbles:true,cancelable:true}));
              return {html,text,cells:[...root.querySelectorAll('td')].map(n=>n.textContent)};
            })()
            """) as? [String: Any]
        let html = try XCTUnwrap(result?["html"] as? String)
        XCTAssertTrue(html.contains("<table"))
        XCTAssertTrue(html.contains("data-pm-slice"))
        XCTAssertEqual(result?["text"] as? String, "Alpha\tBeta")
        XCTAssertEqual(result?["cells"] as? [String], ["Alpha", "Beta", "Alpha", "Beta"])

        let pasteboard = NSPasteboard.general
        let saved = pasteboard.pasteboardItems?.map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        } ?? []
        defer {
            pasteboard.clearContents()
            let items = saved.map { values in
                let item = NSPasteboardItem()
                for (type, data) in values { item.setData(data, forType: type) }
                return item
            }
            pasteboard.writeObjects(items)
        }
        _ = try await web.evaluateJavaScript("""
            window.tableClipboardEditor = document.querySelector('.ProseMirror').editor;
            tableClipboardEditor.commands.undo();
            tableClipboardEditor.commands.focus();
            const cells = [];
            tableClipboardEditor.state.doc.descendants((node,pos) => { if (node.type.name === 'tableCell') cells.push(pos); });
            window.tableClipboardPositions = cells;
            tableClipboardEditor.commands.setCellSelection({anchorCell:cells[0],headCell:cells[1]});
            """)
        window.makeFirstResponder(web)
        pasteboard.clearContents()
        XCTAssertTrue(find.rich?.performEditingCommand("copy") == true)
        for _ in 0..<100 where pasteboard.string(forType: .html) == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(pasteboard.string(forType: .html)?.contains("<table") == true)
        XCTAssertEqual(pasteboard.string(forType: .string), "Alpha\tBeta")
        _ = try await web.evaluateJavaScript("""
            tableClipboardEditor.commands.setCellSelection({anchorCell:tableClipboardPositions[2],headCell:tableClipboardPositions[3]});
            """)
        XCTAssertTrue(find.rich?.performEditingCommand("paste") == true)
        for _ in 0..<100 {
            if try await web.evaluateJavaScript("document.querySelectorAll('td')[2].textContent") as? String == "Alpha" { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let cells = try await web.evaluateJavaScript("[...document.querySelectorAll('td')].map(n=>n.textContent)")
        XCTAssertEqual(cells as? [String], ["Alpha", "Beta", "Alpha", "Beta"])
        XCTAssertTrue(find.rich?.performEditingCommand("cut") == true)
        for _ in 0..<100 {
            if try await web.evaluateJavaScript("document.querySelectorAll('td')[2].textContent") as? String == "" { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let cutCells = try await web.evaluateJavaScript("[...document.querySelectorAll('td')].map(n=>n.textContent)")
        XCTAssertEqual(cutCells as? [String], ["Alpha", "Beta", "", ""])
        _ = try await web.evaluateJavaScript("tableClipboardEditor.commands.undo()")
        let restored = try await web.evaluateJavaScript("[...document.querySelectorAll('td')].map(n=>n.textContent)")
        XCTAssertEqual(restored as? [String], ["Alpha", "Beta", "Alpha", "Beta"])
        let singleCell = try await web.evaluateJavaScript("""
            (() => {
              const editor = tableClipboardEditor;
              const cell = tableClipboardPositions[0];
              editor.commands.setTextSelection({from:cell+2,to:cell+7});
              editor.commands.insertContent('北极星');
              editor.commands.setCellSelection({anchorCell:cell,headCell:cell});
              const copy = () => {
                const data = new DataTransfer();
                editor.view.dom.dispatchEvent(new ClipboardEvent('copy',{clipboardData:data,bubbles:true,cancelable:true}));
                return data.getData('text/plain');
              };
              const cellText = copy();
              editor.commands.setTextSelection({from:cell+2,to:cell+5});
              return {cell:cellText,text:copy()};
            })()
            """) as? [String: String]
        XCTAssertEqual(singleCell?["cell"], "北极星")
        XCTAssertEqual(singleCell?["text"], "北极星")
        let field = NSTextView(frame: .init(x: 0, y: 0, width: 100, height: 30))
        container.addSubview(field)
        window.makeFirstResponder(field)
        XCTAssertFalse(find.rich?.performEditingCommand("copy") == true)
        field.removeFromSuperview()
    }

    func testHybridEditorRoundTrip() async throws {
        _ = NSApplication.shared
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_TEST_SIDEBAR"])
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "example.md")
        let source = """
        ---
        title: 复盘
        ---

        # 标题

        [[笔记]] 与 _今天_

        **重复段落** 与 `<tag>`

        **重复段落** 与 `<tag>`

        **版本 · 基线 `abc123`**

        *斜体 `x`* 和 ~~删除 `y`~~

        [`目录`](docs/) 和 [普通链接](https://example.org) 与 `独立代码`，另有 [受限](javascript:alert(1))

        ![图](sample.png)

        | A | B |
        | :--- | ---: |
        | [`阳光`](https://example.org/海浪) | 海浪 |

        - [ ] 检查

        ![录音](./audio.wav)
        """
        try source.write(to: file, atomically: true, encoding: .utf8)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        try bitmap.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "sample.png"))
        let editor = JournalEditor(), find = PageSearch()
        let entry = try Entry.openedMarkdown(file)
        try editor.open(entry, root: folder)
        var fallback = false
        var addedTerm = ""
        func viewFor(_ note: Entry) -> HybridEditor {
            HybridEditor(resource: URL(fileURLWithPath: path).deletingLastPathComponent().appending(path: "Manuscript.html"),
                         editor: editor, find: find, entry: note.id, dark: false, reading: ReadingStyle(), liveWidth: nil,
                         leave: {}, back: {}, fallback: { fallback = true }, notes: [note], addTerm: { addedTerm = $0 })
        }
        let view = viewFor(entry)
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 700, height: 540),
                              styleMask: .borderless, backing: .buffered, defer: false)
        let host = NSHostingView(rootView: view)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let web = try XCTUnwrap(webView(in: host))
        func waitFor(_ condition: String, check: () -> Bool = { true }) async throws {
            for _ in 0..<100 {
                if fallback { XCTFail("fallback " + condition); throw Failure("unexpected native fallback: " + condition) }
                if check(), try await web.evaluateJavaScript(condition) as? Bool == true { return }
                try await Task.sleep(for: .milliseconds(35))
            }
            XCTFail("timeout: " + condition)
            throw Failure("timeout: " + condition)
        }
        try await waitFor("""
            document.querySelector('pre.frontmatter') !== null && !!document.querySelector('[data-wikilink]') &&
            document.querySelectorAll('td').length === 2 && document.querySelector('img[data-path]')?.naturalWidth === 4 &&
            document.querySelector('strong code')?.textContent === 'abc123' &&
            document.querySelector('em code')?.textContent === 'x' &&
            document.querySelector('s code')?.textContent === 'y' &&
            document.querySelector('a[href="docs/"] code')?.textContent === '目录' &&
            document.querySelector('td a[href="https://example.org/海浪"] code')?.textContent === '阳光' &&
            document.querySelector('a[href="https://example.org"]')?.textContent === '普通链接' &&
            !document.querySelector('a[href^=javascript]') &&
            [...document.querySelectorAll('p > code')].some(n => n.textContent === '独立代码')
            """)
        XCTAssertFalse(editor.dirty)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), source)
        _ = try await web.evaluateJavaScript("document.querySelector('input[type=checkbox]').click()")
        try await waitFor("true") { editor.draft.contains("[x]") }
        XCTAssertTrue(editor.draft.contains("[[笔记]] 与 _今天_"))
        find.open(replace: true)
        find.query = "重复段落"
        try await waitFor("true") { find.ranges.count == 2 }
        find.replacement = "只改一处"
        find.replace(all: false)
        try await waitFor("true") {
            editor.draft.contains("只改一处") && editor.draft.contains("**重复段落** 与 `<tag>`")
        }
        find.query = "版本"
        try await waitFor("!!document.querySelector('strong .search-match-active')") { find.ranges.count == 1 }
        find.replacement = "新版"
        find.replace(all: false)
        try await waitFor("true") { editor.draft.contains("新版") }
        XCTAssertTrue(editor.draft.contains("**新版 · 基线 `abc123`**"))
        _ = try await web.evaluateJavaScript("""
            document.querySelector('.ProseMirror').dispatchEvent(new KeyboardEvent('keydown',
                {key:'z',code:'KeyZ',metaKey:true,bubbles:true,cancelable:true}))
            """)
        try await waitFor("true") { editor.draft.contains("**版本 · 基线 `abc123`**") }
        find.query = "海浪"
        try await waitFor("!!document.querySelector('td .search-match-active')") { find.ranges.count == 1 }
        find.replacement = "明月"
        find.replace(all: true)
        try await waitFor("true") { editor.draft.contains("明月") }
        _ = try await web.evaluateJavaScript("""
            document.querySelector('.ProseMirror').dispatchEvent(new KeyboardEvent('keydown',
                {key:'z',code:'KeyZ',metaKey:true,bubbles:true,cancelable:true}))
            """)
        try await waitFor("document.querySelector('td:last-child').textContent === '海浪'") {
            editor.draft.contains("| 海浪 |") && editor.draft.contains("[x]")
        }
        find.replace(all: true)
        try await waitFor("true") { editor.draft.contains("明月") }
        find.close(restore: false)
        try editor.save()
        try editor.open(entry, root: folder)
        editor.toggleSource()
        let saved = try XCTUnwrap(editor.displayedText)
        for fragment in ["title: 复盘", "_今天_", "![图](sample.png)", "明月", "[x]", AudioReference.recording] {
            XCTAssertTrue(saved.contains(fragment), saved)
        }
        let edited = source.replacingOccurrences(of: "重复段落", with: "只改一处",
                                                 range: source.range(of: "重复段落"))
        XCTAssertEqual(saved, edited.replacingOccurrences(of: "| 海浪 |", with: "| 明月 |")
            .replacingOccurrences(of: "[ ]", with: "[x]"))
        editor.toggleSource()
        editor.edit()
        editor.draft = """
        # 访谈笔记

        这是一篇保存在本地的 **Markdown 笔记**，下方有表格和任务。

        ## 问题和跟进

        | 主题 | 反馈 |
        | --- | --- |
        | 录音 | 暂停后继续 |
        | 文章 | 调整阅读宽度 |

        - [x] 检查标题
        - [ ] 查看 [[录音记录]]

        > 记录这一次谈话的重点。
        """
        try await waitFor("document.querySelector('blockquote')?.textContent === '记录这一次谈话的重点。'")
        let rich = try XCTUnwrap(find.rich)
        rich.focus(title: true)
        rich.format(.bold)
        try await waitFor("!!document.querySelector('h1 strong')") { editor.draft.contains("**访谈笔记**") }
        _ = try await web.evaluateJavaScript("""
            document.querySelector('.ProseMirror').dispatchEvent(new KeyboardEvent('keydown',
                {key:'z', code:'KeyZ', metaKey:true, bubbles:true, cancelable:true}))
            """)
        try await waitFor("!document.querySelector('h1 strong')") { editor.draft.hasPrefix("# 访谈笔记\n") }
        let engineAbsent = try await web.evaluateJavaScript("window.soundinkMermaid === undefined")
        XCTAssertEqual(engineAbsent as? Bool, true)
        editor.draft = "~~~mermaid\nflowchart TD\nA --> B\n~~~\n\n$$\nx^2\n$$"
        try await waitFor("!!document.querySelector('.katex') && !!document.querySelector('.code-options')")
        try await waitFor("document.querySelector('.ProseMirror img[alt=Mermaid]')?.naturalWidth > 0 && !document.querySelector('.ProseMirror img[alt=Mermaid]').hidden")
        let diagramFits = try await web.evaluateJavaScript("document.querySelector('img[alt=Mermaid]').getBoundingClientRect().width < 200")
        XCTAssertEqual(diagramFits as? Bool, true)
        XCTAssertTrue(editor.draft.contains("flowchart TD"))
        _ = try await web.evaluateJavaScript("window.firstDiagramEngine = window.soundinkMermaid")
        _ = try await web.evaluateJavaScript("document.querySelector('.code-options button').click()")
        try await waitFor("document.querySelector('pre')?.hidden === false && document.querySelector('img[alt=Mermaid]')?.hidden === true")
        _ = try await web.evaluateJavaScript("document.querySelector('.code-options button').click()")
        try await waitFor("document.querySelector('pre')?.hidden === true && document.querySelector('img[alt=Mermaid]')?.hidden === false")
        for diagram in ["sequenceDiagram\nAlice->>Bob: Hello", "gantt\n title Plan\n dateFormat YYYY-MM-DD\n Task :2026-01-01, 2d", "flowchart TD\nA --> B"] {
            editor.draft = "```mermaid\n" + diagram + "\n```"
            try await waitFor("document.querySelector('.ProseMirror img[alt=Mermaid]')?.naturalWidth > 0 && !document.querySelector('.ProseMirror img[alt=Mermaid]').hidden")
            XCTAssertEqual(editor.draft, "```mermaid\n" + diagram + "\n```")
        }
        let engineReused = try await web.evaluateJavaScript("window.firstDiagramEngine === window.soundinkMermaid")
        XCTAssertEqual(engineReused as? Bool, true)
        editor.draft = "```mermaid\nthis is invalid\n```"
        try await waitFor("document.querySelector('.diagram-error')?.hidden === false && document.querySelector('pre')?.hidden === false")
        editor.draft = "~~~mermaid\nflowchart TD\nA --> B\n~~~\n\n$$\nx^2\n$$"
        try await waitFor("!!document.querySelector('.katex')")
        _ = try await web.evaluateJavaScript("document.querySelector('.katex').click()")
        try await waitFor("!!document.querySelector('dialog textarea')")
        _ = try await web.evaluateJavaScript("document.querySelector('dialog textarea').value='y^2'; document.querySelector('dialog button').click()")
        try await waitFor("true") { editor.draft.contains("y^2") }
        editor.draft = "# 标题\n\n段落"
        try await waitFor("document.querySelector('h1')?.textContent === '标题'")
        rich.focus(title: true)
        rich.format(.link)
        try await waitFor("!!document.querySelector('.note-popup input')")
        _ = try await web.evaluateJavaScript("document.querySelector('.note-popup input').value='https://example.org'; document.querySelector('.note-popup:not([hidden]) button').click()")
        try await waitFor("!!document.querySelector('h1 a')") { editor.draft.contains("[标题](https://example.org)") }
        _ = try await web.evaluateJavaScript("document.querySelector('h1 a').click()")
        try await waitFor("!document.querySelector('.note-popup input')")
        _ = try await web.evaluateJavaScript("document.querySelector('h1 a').dispatchEvent(new PointerEvent('pointerover',{bubbles:true}))")
        try await waitFor("document.querySelector('.link-preview')?.hidden === false")
        _ = try await web.evaluateJavaScript("document.querySelector('[data-link-action=edit]').click()")
        try await waitFor("document.querySelectorAll('.note-popup:not([hidden]) button').length === 2")
        _ = try await web.evaluateJavaScript("document.querySelector('.note-popup:not([hidden]) button:last-child').click()")
        try await waitFor("!document.querySelector('h1 a')") { editor.draft == "# 标题\n\n段落" }
        editor.draft = "# 标题\n\n/tod"
        try await waitFor("document.querySelector('p')?.textContent === '/tod'")
        _ = try await web.evaluateJavaScript("""
            (() => {
              const p = document.querySelector('p'), selection = window.getSelection();
              selection.collapse(p.firstChild, 4);
              p.focus();
              document.execCommand('insertText',false,'o');
            })()
            """)
        try await waitFor("document.querySelector('.note-popup:not([hidden]) button')?.textContent === '任务清单'")
        _ = try await web.evaluateJavaScript("document.querySelector('.note-popup:not([hidden]) button').click()")
        try await waitFor("!!document.querySelector('input[type=checkbox]')")
        editor.draft = "# 标题\n\n| A | B | C |\n| --- | --- | --- |\n| 1 | 2 | 3 |"
        try await waitFor("document.querySelectorAll('td').length === 3")
        _ = try await web.evaluateJavaScript("""
            (() => {
              const cell = document.querySelector('td:last-child'), box = cell.getBoundingClientRect();
              cell.dispatchEvent(new MouseEvent('contextmenu',{bubbles:true,clientX:box.x+12,clientY:box.y+12}));
              document.querySelector('.note-popup:not([hidden]) button').click();
            })()
            """)
        try await waitFor("document.querySelectorAll('td').length === 6")
        _ = try await web.evaluateJavaScript("""
            document.querySelector('.ProseMirror').dispatchEvent(new KeyboardEvent('keydown',
                {key:'z',code:'KeyZ',metaKey:true,bubbles:true,cancelable:true}))
            """)
        try await waitFor("document.querySelectorAll('td').length === 3")
        editor.draft = "# 标题\n\n段落"
        try await waitFor("document.querySelector('p')?.textContent === '段落'")
        _ = try await web.evaluateJavaScript("""
            (() => {
              const p = document.querySelector('p');
              window.getSelection().collapse(p.firstChild,2);
              document.execCommand('insertText',false,'[[标');
            })()
            """)
        try await waitFor("document.querySelector('.note-popup:not([hidden]) button')?.textContent === '标题'")
        _ = try await web.evaluateJavaScript("""
            document.querySelector('.ProseMirror').dispatchEvent(new KeyboardEvent('keydown',
                {key:'Enter',code:'Enter',bubbles:true,cancelable:true}))
            """)
        try await waitFor("!!document.querySelector('[data-wikilink]')") { editor.draft.contains("[[标题]]") }
        _ = try await web.evaluateJavaScript("""
            (() => {
              const dt = new DataTransfer();
              const canvas = document.createElement('canvas');
              canvas.width = 12;
              const bytes = Uint8Array.from(atob(canvas.toDataURL().split(',')[1]), c => c.charCodeAt(0));
              dt.items.add(new File([bytes], 'picture.png', {type:'image/png'}));
              document.querySelector('.ProseMirror').dispatchEvent(new ClipboardEvent('paste',
                {clipboardData:dt,bubbles:true,cancelable:true}));
            })()
            """)
        try await waitFor("document.querySelector('img[data-path]')?.naturalWidth === 12") { editor.draft.contains("![图片]") }
        let imageText = try XCTUnwrap(editor.draft.components(separatedBy: "\n").first { $0.hasPrefix("![图片]") })
        XCTAssertNotNil(ManuscriptBlocks.decode(imageText, file: file))
        editor.draft = "# 标题\n\n| A | B | C | D | E | F | G | H |\n| --- | --- | --- | --- | --- | --- | --- | --- |\n| 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |\n\n![图](sample.png)"
        try await waitFor("document.querySelectorAll('td').length === 8 && document.querySelector('img[data-path]')?.naturalWidth === 4")
        let printLayout = try await web.evaluateJavaScript("""
            (() => {
              const table = document.querySelector('table');
              const img = document.querySelector('img[data-path]');
              return table.querySelectorAll('td').length === 8 && img.naturalWidth === 4 &&
                [...document.styleSheets].some(s => [...s.cssRules].some(r => r.cssText.includes('@media print')));
            })()
            """)
        XCTAssertEqual(printLayout as? Bool, true)
        let pdf = try await web.pdf(configuration: WKPDFConfiguration())
        XCTAssertTrue(pdf.starts(with: Data("%PDF".utf8)))
        let printInfo = NSPrintInfo.shared.copy() as! NSPrintInfo
        let printed = try await HybridEditor.Coordinator.printPDF(web, info: printInfo)
        XCTAssertGreaterThan(printed.pageCount, 0)
        let first = try XCTUnwrap(printed.page(at: 0))
        XCTAssertTrue(first.string?.contains("H") == true)
        XCTAssertTrue(first.string?.contains("8") == true)
        XCTAssertTrue(first.bounds(for: .mediaBox).width <= printInfo.paperSize.width)
        XCTAssertNotNil(printed.printOperation(for: printInfo, scalingMode: .pageScaleDownToFit, autoRotate: false))
        editor.draft = "# 测试\n\n**粗体词语** 和普通文字"
        try await waitFor("!!document.querySelector('strong')")
        _ = try await web.evaluateJavaScript("""
            (() => {
              const word = document.querySelector('strong').firstChild;
              window.getSelection().collapse(word,2);
              document.dispatchEvent(new Event('selectionchange'));
            })()
            """)
        try await waitFor("true") { find.richActive.contains("bold") }
        let copied = try await web.evaluateJavaScript("""
            (() => {
              const dt = new DataTransfer();
              const word = document.querySelector('strong').firstChild;
              window.getSelection().setBaseAndExtent(word,0,word,4);
              document.dispatchEvent(new Event('selectionchange'));
              return true;
            })()
            """)
        XCTAssertEqual(copied as? Bool, true)
        try await Task.sleep(for: .milliseconds(100))
        let selection = try await web.evaluateJavaScript("""
            (() => {
              const dt = new DataTransfer();
              document.querySelector('.ProseMirror').dispatchEvent(new ClipboardEvent('copy',
                {clipboardData:dt,bubbles:true,cancelable:true}));
              return dt.getData('text/plain');
            })()
            """)
        XCTAssertEqual(selection as? String, "**粗体词语**")
        func markSelection(_ selector: String, _ key: String, prefix: Int = 0) async throws {
            _ = try await web.evaluateJavaScript("""
                (() => {
                  const node = document.querySelector('\(selector)');
                  document.querySelector('.ProseMirror').focus();
                  const range = document.createRange();
                  range.selectNodeContents(node);
                  if (\(prefix)) range.setEnd(node.firstChild,\(prefix));
                  getSelection().removeAllRanges();
                  getSelection().addRange(range);
                  document.dispatchEvent(new Event('selectionchange'));
                })()
                """)
            try await Task.sleep(for: .milliseconds(80))
            _ = try await web.evaluateJavaScript("""
                (() => {
                  const rect = getSelection().getRangeAt(0).getBoundingClientRect();
                  document.querySelector('\(selector)').dispatchEvent(new MouseEvent('contextmenu',
                    {bubbles:true,cancelable:true,clientX:rect.left+3,clientY:rect.top+4}));
                })()
                """)
            try await waitFor("!!document.querySelector('[data-command=highlight]')")
            if key != "highlight" && key != "addTerm" {
                _ = try await web.evaluateJavaScript("document.querySelector('[data-command=ink]').dispatchEvent(new MouseEvent('mouseenter'))")
                try await waitFor("document.querySelectorAll('.text-menu').length === 2 && !getSelection().isCollapsed")
            }
            _ = try await web.evaluateJavaScript("document.querySelector('[data-command=\(key)]').click()")
            try await waitFor("!document.querySelector('.text-menu')")
        }
        editor.draft = "今天**确认预算**。"
        try await waitFor("document.querySelector('strong')?.textContent === '确认预算'")
        try await markSelection("strong","addTerm")
        try await waitFor("true") { addedTerm == "确认预算" }
        XCTAssertEqual(editor.draft, "今天**确认预算**。")
        try await markSelection("strong","highlight")
        try await waitFor("document.querySelector('mark')?.textContent === '确认预算'") { editor.draft.contains("==") }
        let highlighted = editor.draft
        try await markSelection("mark","blue")
        try await waitFor("document.querySelector('[data-ink=blue]')?.textContent === '确认预算'") {
            editor.draft.contains("#175CD3")
        }
        let marked = editor.draft
        _ = try await web.evaluateJavaScript("""
            document.querySelector('.ProseMirror').dispatchEvent(new KeyboardEvent('keydown',
                {key:'z',code:'KeyZ',metaKey:true,bubbles:true,cancelable:true}))
            """)
        try await waitFor("!document.querySelector('[data-ink]')") { editor.draft == highlighted }
        editor.draft = "切换"
        try await waitFor("document.querySelector('p')?.textContent === '切换'")
        editor.draft = marked
        try await waitFor("""
            document.querySelector('p')?.textContent === '今天确认预算。' &&
            ['mark','strong','[data-ink=blue]'].every(s=>document.querySelector(s)?.textContent === '确认预算')
            """)
        try await markSelection("[data-ink=blue]","red")
        try await waitFor("!!document.querySelector('[data-ink=red]')") { !editor.draft.contains("#175CD3") }
        try await markSelection("[data-ink=red]","default")
        try await waitFor("!document.querySelector('[data-ink]')") { editor.draft == highlighted }
        try await markSelection("mark","highlight")
        try await waitFor("!document.querySelector('mark')") { editor.draft == "今天**确认预算**。" }
        editor.draft = ##"<span style="color:#175CD3">==预算还没确认==</span>。明天回电。"##
        try await waitFor("document.querySelector('[data-ink=blue]')?.textContent === '预算还没确认' && !!document.querySelector('mark')")
        editor.draft = "| A | B |\n| :--- | ---: |\n| [报价](https://example.org) | 已确认 |"
        try await waitFor("document.querySelector('td a')?.textContent === '报价'")
        try await markSelection("td a","green")
        try await waitFor("!!document.querySelector('td [data-ink=green]')") { editor.draft.contains("#087443") }
        let tableInk = editor.draft
        XCTAssertTrue(tableInk.contains("| :--- | ---: |"))
        XCTAssertTrue(tableInk.contains("https://example.org"))
        editor.draft = "切换"
        try await waitFor("document.querySelector('p')?.textContent === '切换'")
        editor.draft = tableInk
        try await waitFor("document.querySelector('td a')?.textContent === '报价' && !!document.querySelector('td [data-ink=green]')")
        editor.draft = "==工作计划=="
        try await waitFor("document.querySelector('mark')?.textContent === '工作计划'")
        try await markSelection("mark","blue",prefix: 2)
        try await waitFor("document.querySelector('[data-ink=blue]')?.textContent === '工作'") { editor.draft.contains("#175CD3") }
        let partial = editor.draft
        editor.draft = "切换"
        try await waitFor("document.querySelector('p')?.textContent === '切换'")
        editor.draft = partial
        try await waitFor("""
            document.querySelector('[data-ink=blue]')?.textContent === '工作' &&
            [...document.querySelectorAll('mark')].map(el=>el.textContent).join('') === '工作计划'
            """)
        let literal = """
        # 占位符

        - 路径 `skills/<name>/`
        - 版本 `V<major>.<minor>.<patch>`

        ```html
        <section>示例</section>
        ```

        ~~~text
        <title>示例</title>
        ~~~

        结束
        """
        editor.draft = literal
        try await waitFor("""
            [...document.querySelectorAll('li code')].map(n=>n.textContent).join('|') ===
                'skills/<name>/|V<major>.<minor>.<patch>' &&
            [...document.querySelectorAll('pre code')].map(n=>n.textContent.trim()).join('|') ===
                '<section>示例</section>|<title>示例</title>' &&
            !document.querySelector('.ProseMirror section, .ProseMirror title')
            """)
        XCTAssertEqual(editor.draft, literal)
        find.open(replace: true)
        find.query = "结束"
        try await waitFor("true") { find.ranges.count == 1 }
        find.replacement = "完成"
        find.replace(all: true)
        try await waitFor("true") { editor.draft.hasSuffix("完成") }
        XCTAssertEqual(editor.draft, literal.replacingOccurrences(of: "结束", with: "完成"))
        find.close(restore: false)
        try editor.save()
        try editor.open(entry, root: folder)
        try await waitFor("document.querySelector('.ProseMirror h1')?.textContent === '占位符'")
        let copy = folder.appending(path: "copy.md")
        let same = try String(contentsOf: file, encoding: .utf8)
        try same.write(to: copy, atomically: true, encoding: .utf8)
        let second = try Entry.openedMarkdown(copy)
        _ = try await web.evaluateJavaScript("document.querySelector('.ProseMirror').dataset.previous = 'yes'")
        find.open(replace: false)
        find.query = "完成"
        try await waitFor("!!document.querySelector('.search-match-active')") { find.ranges.count == 1 }
        find.close(restore: false)
        try editor.open(second, root: folder)
        host.rootView = viewFor(second)
        host.layoutSubtreeIfNeeded()
        XCTAssertTrue(find.rich?.web === web)
        try await waitFor("!document.querySelector('.ProseMirror[data-previous], .search-match-active') && document.querySelector('.ProseMirror h1')?.textContent === '占位符'")
        _ = try await web.evaluateJavaScript("""
            document.querySelector('.ProseMirror').dispatchEvent(new KeyboardEvent('keydown',
                {key:'z',code:'KeyZ',metaKey:true,bubbles:true,cancelable:true}))
            """)
        XCTAssertFalse(editor.dirty)
        XCTAssertEqual(editor.document?.text, same)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), same)
        XCTAssertEqual(try String(contentsOf: copy, encoding: .utf8), same)
        editor.edit()
        editor.draft = "行内 `<name>` 和 <details>raw</details>"
        for _ in 0..<100 where !fallback { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertTrue(fallback)
        XCTAssertEqual(editor.draft, "行内 `<name>` 和 <details>raw</details>")
    }

    func testReclaimPolicyKeepsShortNotesAndRecognizesHeavyContent() {
        XCTAssertFalse(HybridEditor.shouldReclaim(after: "# Short\n\nOrdinary text"))
        XCTAssertTrue(HybridEditor.shouldReclaim(after: String(repeating: "line\n", count: 600)))
        XCTAssertTrue(HybridEditor.shouldReclaim(after: "# Diagram\n\n~~~~ Mermaid\nflowchart TD\nA-->B\n~~~~"))
        XCTAssertTrue(HybridEditor.shouldReclaim(after: String(repeating: "x", count: 128 * 1024 + 1)))
    }

    func testReusedEditorLoadsRelativeImagesFromCurrentNote() async throws {
        _ = NSApplication.shared
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_TEST_SIDEBAR"])
        let resource = URL(fileURLWithPath: path).deletingLastPathComponent().appending(path: "Manuscript.html")
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let editor = JournalEditor(), find = PageSearch()
        let source = "# 同名\n\n![图](image.png)\n"
        func note(_ width: Int, text: String? = nil) throws -> Entry {
            let dir = folder.appending(path: String(width))
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let file = dir.appending(path: "note.md")
            try (text ?? source).write(to: file, atomically: true, encoding: .utf8)
            let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: 4,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0))
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: dir.appending(path: "image.png"))
            return try Entry.openedMarkdown(file)
        }
        func view(_ entry: Entry) -> ManuscriptHost {
            ManuscriptHost(editor: HybridEditor(resource: resource, editor: editor, find: find, entry: entry.id, dark: false,
                         reading: ReadingStyle(), liveWidth: nil, leave: {}, back: {}, fallback: { XCTFail("fallback") }))
        }
        let heavyText = source + String(repeating: "\n正文\n", count: 620)
        let first = try note(4), second = try note(8), heavy = try note(12, text: heavyText)
        try editor.open(first, root: folder)
        let host = NSHostingView(rootView: view(first))
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 700, height: 540),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let web = try XCTUnwrap(webView(in: host))
        for (index, entry) in [first, second, first, heavy, first].enumerated() {
            if index > 0 {
                try editor.open(entry, root: folder)
                host.rootView = view(entry)
                host.layoutSubtreeIfNeeded()
            }
            let expected = entry.id == second.id ? 8 : entry.id == heavy.id ? 12 : 4
            let condition = "document.querySelector('img[data-path]')?.naturalWidth === " + String(expected)
            var loaded = false
            for _ in 0..<100 {
                if try await find.rich?.web?.evaluateJavaScript(condition) as? Bool == true { loaded = true; break }
                try await Task.sleep(for: .milliseconds(25))
            }
            XCTAssertTrue(loaded)
            XCTAssertEqual(find.rich?.web === web, index < 4)
            XCTAssertFalse(editor.dirty)
            XCTAssertEqual(try String(contentsOf: entry.original, encoding: .utf8), entry.id == heavy.id ? heavyText : source)
        }
        try editor.open(heavy, root: folder)
        host.rootView = view(heavy)
        host.layoutSubtreeIfNeeded()
        for _ in 0..<100 {
            if try await find.rich?.web?.evaluateJavaScript("document.querySelector('img[data-path]')?.naturalWidth === 12") as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        for entry in [first, second] {
            try editor.open(entry, root: folder)
            host.rootView = view(entry)
            host.layoutSubtreeIfNeeded()
        }
        var latestLoaded = false
        for _ in 0..<100 {
            if try await find.rich?.web?.evaluateJavaScript("document.querySelector('img[data-path]')?.naturalWidth === 8") as? Bool == true { latestLoaded = true; break }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(latestLoaded)
        XCTAssertEqual(editor.document?.id, second.id)
        XCTAssertFalse(editor.dirty)
    }

    func testHybridRecordingKeepsTimestampAndAudio() async throws {
        _ = NSApplication.shared
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_TEST_SIDEBAR"])
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let stamp = "2026年12月26日 星期六 10:25:31"
        let original = "# \(stamp)\n\n\(AudioReference.recording)\n\n上午的记录。下午见到朋友。\n"
        try Data(stamp.utf8).write(to: folder.appending(path: "started"))
        try Data("audio".utf8).write(to: folder.appending(path: "audio.wav"))
        try Data(original.utf8).write(to: folder.appending(path: "original.md"))
        let entry = try Entry(folder)
        let editor = JournalEditor(), find = PageSearch()
        try editor.open(entry, root: folder)
        let view = HybridEditor(resource: URL(fileURLWithPath: path).deletingLastPathComponent().appending(path: "Manuscript.html"), editor: editor, find: find,
                                entry: entry.id, dark: false, reading: ReadingStyle(), liveWidth: 540,
                                leave: {}, back: {}, fallback: { XCTFail("native fallback") })
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 700, height: 540),
                              styleMask: .borderless, backing: .buffered, defer: false)
        let host = NSHostingView(rootView: view)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let web = try XCTUnwrap(webView(in: host))
        editor.edit()
        find.open(replace: true)
        find.query = "朋友"
        for _ in 0..<100 where find.ranges.isEmpty { try await Task.sleep(for: .milliseconds(35)) }
        XCTAssertEqual(find.ranges.count, 1)
        let heading = try await web.evaluateJavaScript("document.querySelector('h1')?.textContent")
        XCTAssertEqual(heading as? String, "上午的记录。")
        find.replacement = "同学"
        find.replace(all: false)
        for _ in 0..<100 where !editor.dirty { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(editor.snapshot, original.replacingOccurrences(of: "朋友", with: "同学"))
        XCTAssertEqual(editor.attachments.count, 1)
    }

    func testButtonHintsAcrossNativeAndWebControls() async throws {
        _ = NSApplication.shared
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_TEST_SIDEBAR"])
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 370, height: 180),
                              styleMask: .borderless, backing: .buffered, defer: false)
        let tools = TypographyWeb(resource: URL(filePath: path), dark: false,
            editor: JournalEditor(), find: PageSearch(), entry: "hint", fallback: { XCTFail("WebKit fallback") })
        let host = NSHostingView(rootView: HStack {
            ToolButton("开始录音", "mic") { XCTFail("Unexpected recording") }
            ToolButton("本地校对", "text.badge.checkmark") { XCTFail("Unexpected review") }
            tools.frame(width: 144, height: 28)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).overlay { ButtonHintLayer().allowsHitTesting(false) })
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        func targets(_ view: NSView) -> [HintTarget] {
            if let target = view as? HintTarget { return [target] }
            return view.subviews.flatMap { targets($0) }
        }
        let web = try XCTUnwrap(webView(in: host))
        for _ in 0..<100 {
            if try await web.evaluateJavaScript("!!document.querySelector('[aria-label=粗体] svg')") as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        let record = try XCTUnwrap(targets(host).first { $0.text == "开始录音" })
        let review = try XCTUnwrap(targets(host).first { $0.text == "本地校对" })
        XCTAssertEqual(record.bounds.size, NSSize(width: 28, height: 28))
        XCTAssertNil(record.hitTest(.zero))
        record.updateTrackingAreas()
        XCTAssertTrue(record.trackingAreas.contains { $0.options.contains([.mouseEnteredAndExited, .inVisibleRect]) })
        let enter = try XCTUnwrap(NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        let exit = try XCTUnwrap(NSEvent.enterExitEvent(with: .mouseExited, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1, trackingNumber: 0, userData: nil))
        let hint = try XCTUnwrap(ButtonHint.inWindow(window))
        XCTAssertNil(hint.hitTest(.zero))
        defer { hint.leave(web); hint.leave(review); hint.leave(record) }
        record.mouseEntered(with: enter)
        record.mouseExited(with: exit)
        try await Task.sleep(for: .milliseconds(190))
        XCTAssertNil(hint.visibleText)
        let started = Date()
        record.mouseEntered(with: enter)
        XCTAssertNil(hint.visibleText)
        for _ in 0..<50 where hint.visibleText == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(hint.visibleText, "开始录音")
        let first = Date()
        review.mouseEntered(with: enter)
        record.mouseExited(with: exit)
        for _ in 0..<10 where hint.visibleText != "本地校对" { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(hint.visibleText, "本地校对")
        print("hint latency in seconds, first and switch sampled after", first.timeIntervalSince(started), Date().timeIntervalSince(first))
        review.mouseExited(with: exit)
        XCTAssertNil(hint.visibleText)
        _ = try await web.evaluateJavaScript("""
            const icon = document.querySelector('[aria-label=粗体] svg');
            icon.dispatchEvent(new PointerEvent('pointerover',{bubbles:true}));
            icon.dispatchEvent(new PointerEvent('pointerout',{bubbles:true,relatedTarget:icon.parentElement}));
            """)
        for _ in 0..<30 where hint.visibleText == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(hint.visibleText, "粗体")
        let bubble = try XCTUnwrap(hint.subviews.last)
        XCTAssertTrue(hint.bounds.contains(bubble.frame))
        XCTAssertFalse(web.convert(web.bounds, to: hint).intersects(bubble.frame))
        XCTAssertNil(bubble.hitTest(.zero))
        _ = try await web.evaluateJavaScript("icon.dispatchEvent(new PointerEvent('pointerout',{bubbles:true}))")
        for _ in 0..<30 where hint.visibleText != nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNil(hint.visibleText)
        record.mouseEntered(with: enter)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        try await Task.sleep(for: .milliseconds(190))
        XCTAssertNil(hint.visibleText)
    }

    func testRealControlsAndSingleRowAtMinimumWidth() async throws {
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_TEST_SIDEBAR"])
        _ = NSApplication.shared
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 194, height: 335),
                              styleMask: .borderless, backing: .buffered, defer: false)
        let view = TypographyWeb(resource: URL(fileURLWithPath: path), dark: true,
                                 editor: JournalEditor(), find: PageSearch(), entry: "test",
                                 fallback: { XCTFail("WebKit fallback") })
        let host = NSHostingView(rootView: view)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let web = try XCTUnwrap(webView(in: host))
        func waitFor(_ condition: String) async throws {
            for _ in 0..<100 {
                if try await web.evaluateJavaScript(condition) as? Bool == true { return }
                try await Task.sleep(for: .milliseconds(40))
            }
            XCTFail(condition)
        }
        try await waitFor("document.querySelectorAll('.format-group button').length === 19")
        for width in [474, 561, 562, 674, 780, 1024] {
            window.setContentSize(.init(width: width, height: 36))
            host.layoutSubtreeIfNeeded()
            try await waitFor("window.innerWidth === " + String(width))
            let layout = try await web.evaluateJavaScript("""
                (() => {
                  const bar = document.querySelector('.format-bar');
                  const buttons = [...bar.querySelectorAll('button')];
                  return getComputedStyle(bar).scrollbarWidth === 'none' && getComputedStyle(bar).overflowX === 'auto' &&
                    bar.scrollWidth <= bar.clientWidth && new Set(buttons.map(b => b.getBoundingClientRect().y)).size === 1 &&
                    buttons[0].ariaLabel === '粗体' && buttons[18].ariaLabel === '插入表格' &&
                    buttons.length === 19 && buttons.every(b => b.hasAttribute('data-hint')) &&
                    !document.querySelector('select, input, .size-control, [title]');
                })()
                """)
            XCTAssertEqual(layout as? Bool, true, "width " + String(width))
        }
    }

    func testNativeNoteToolsHaveNoWebKitAndKeepFiveHints() throws {
        _ = NSApplication.shared
        let view = DocumentTools(windowPinned: .constant(false), dark: false,
                                 source: false, finding: false, status: .saved, perform: { _ in })
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: .init(x: 0,y: 0,width: 144,height: 28),styleMask: .borderless,backing: .buffered,defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        XCTAssertNil(webView(in: host))
        func hints(_ view: NSView) -> [HintTarget] {
            if let target = view as? HintTarget { return [target] }
            return view.subviews.flatMap { hints($0) }
        }
        XCTAssertEqual(hints(host).count, 5)
    }

    func testNativeNoteToolsRenderStatusAndAvailability() async throws {
        _ = NSApplication.shared
        var pinned = false
        let binding = Binding(get: { pinned }, set: { pinned = $0 })
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 144, height: 28),
                              styleMask: .borderless, backing: .buffered, defer: false)
        func view(_ status: SaveStatus) -> DocumentTools {
            DocumentTools(windowPinned: binding, dark: pinned, source: pinned, finding: pinned,
                          status: status, perform: { _ in XCTFail("Rendering must not run commands") })
        }
        let host = NSHostingView(rootView: view(.saved))
        window.contentView = host
        defer { window.contentView = nil }
        func hints(_ view: NSView) -> [HintTarget] {
            if let target = view as? HintTarget { return [target] }
            return view.subviews.flatMap { hints($0) }
        }
        for status in [SaveStatus.saved, .dirty, .external, .failed, .unavailable, .saved] {
            binding.wrappedValue.toggle()
            let expectedPin = pinned ? ["取消窗口置顶", "Stop keeping window on top"] : ["窗口置顶", "Keep window on top"]
            let expectedStatus = [status.indicator.name, status.englishName]
            let availableCount = status == .unavailable ? 2 : 5
            host.rootView = view(status)
            host.layoutSubtreeIfNeeded()
            for _ in 0..<50 {
                let labels = hints(host).map(\.text)
                if labels.contains(where: expectedStatus.contains),
                   labels.contains(where: expectedPin.contains),
                   labels.filter({ !$0.isEmpty }).count == availableCount { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            let labels = hints(host).map(\.text)
            XCTAssertTrue(labels.contains(where: expectedStatus.contains))
            XCTAssertTrue(labels.contains(where: expectedPin.contains))
            XCTAssertEqual(labels.filter { !$0.isEmpty }.count, availableCount)
            XCTAssertNil(webView(in: host))
        }
    }

    func testSettingsNavigationAndEngineSelection() async throws {
        _ = NSApplication.shared
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_TEST_SIDEBAR"])
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 760, height: 550),
                              styleMask: .borderless, backing: .buffered, defer: false)
        var state = SettingsState(engine: SubtitleEngine.whisper.rawValue, dark: true, theme: "深色",
                                  waveform: WaveformStyle.bars.rawValue, scratch: true,
                                  size: 17, letterSpacing: 1.5)
        state.fonts = (1...24).map { .init(name: "font\($0)", label: "字体\($0)") }
        state.version = "V9.8.7 (123)"
        state.notice = "设置操作失败"
        var actions: [SettingsWeb.Action] = []
        let settings = SettingsWeb(resource: URL(fileURLWithPath: path), state: state,
                                   perform: { actions.append($0) }, fallback: { XCTFail("WebKit fallback") })
        let host = NSHostingView(rootView: settings)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let web = try XCTUnwrap(webView(in: host))
        for _ in 0..<100 {
            if try await web.evaluateJavaScript("!!document.querySelector('#template')") as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(40))
        }
        let folder = try await web.evaluateJavaScript("""
            document.querySelectorAll('nav button').length===6 &&
            document.querySelector('header').textContent.includes('V9.8.7 (123)') &&
            document.querySelector('[role=status]').textContent.includes('设置操作失败') &&
            document.body.textContent.includes('忽略文件夹') &&
            document.body.textContent.includes('默认笔记名称') &&
            !document.body.textContent.includes('日记文件夹') &&
            document.body.textContent.includes('版本控制') && document.querySelector('[aria-labelledby=version-control-title]') !== null
            """)
        XCTAssertEqual(folder as? Bool, true)
        let toggle = try await web.evaluateJavaScript("""
            (() => {
                const buttons = document.querySelectorAll('[aria-labelledby=folder-tree-title] button');
                if (buttons.length !== 2 || buttons[1].getAttribute('aria-pressed') !== 'true') return false;
                buttons[0].click();
                window.webkit.messageHandlers.settings.postMessage({action:'foldersEnabled',value:'false'});
                buttons[1].click();
                return true;
            })()
            """)
        XCTAssertEqual(toggle as? Bool, true)
        for _ in 0..<30 where actions.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(actions, [.foldersEnabled(false), .foldersEnabled(true)])
        actions.removeAll()
        func pick(_ selector: String, index: Int, count: Int, cancel: Bool = false) async throws {
            _ = try await web.evaluateJavaScript("""
                document.querySelector('\(selector)').dispatchEvent(new PointerEvent('pointerdown',
                  {bubbles:true, cancelable:true, button:0, pointerType:'mouse'}))
                """)
            let aligned = """
                (() => {
                   const trigger = document.querySelector('\(selector)').getBoundingClientRect();
                   const menu = document.querySelector('.settings-options');
                   if (!menu) return false;
                   const box = menu.getBoundingClientRect();
                   return Math.abs(box.top - trigger.bottom - 5) < 1 && Math.abs(box.left - trigger.left) < 1 &&
                     box.bottom <= innerHeight && box.right <= innerWidth && box.height > 0 &&
                     menu.querySelectorAll('[role=menuitemradio]').length === \(count) &&
                     menu.querySelectorAll('[aria-checked=true]').length === 1;
                })()
                """
            for _ in 0..<40 {
                if try await web.evaluateJavaScript(aligned) as? Bool == true { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            let positioned = try await web.evaluateJavaScript(aligned)
            if positioned as? Bool != true {
                let state = try await web.evaluateJavaScript("""
                    JSON.stringify([innerWidth, innerHeight, document.querySelector('\(selector)').getBoundingClientRect(),
                    document.querySelector('.settings-options')?.getBoundingClientRect(),document.querySelector('.preferences').scrollTop])
                    """)
                XCTFail("Menu position \(selector) \(String(describing: state))")
                return
            }
            if count > 10 {
                let scrollable = try await web.evaluateJavaScript("""
                    (() => {
                        const menu = document.querySelector('.settings-options');
                        menu.scrollTop = menu.scrollHeight;
                        return menu.scrollTop > 0 && menu.lastElementChild.lastElementChild.getBoundingClientRect().bottom
                            <= menu.getBoundingClientRect().bottom;
                    })()
                    """)
                XCTAssertEqual(scrollable as? Bool, true)
            }
            let action = cancel
                ? "document.querySelector('.settings-options').dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true,cancelable:true}))"
                : "document.querySelectorAll('[role=menuitemradio]')[\(index)].click()"
            _ = try await web.evaluateJavaScript(action)
            for _ in 0..<40 {
                if try await web.evaluateJavaScript("!document.querySelector('.settings-options')") as? Bool == true { break }
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        let sort = try await web.evaluateJavaScript("""
            document.querySelector('[aria-label="排序依据"]').value === 'modified' &&
            document.querySelector('[aria-label="排序方向"]').value === 'descending'
            """)
        XCTAssertEqual(sort as? Bool, true)
        try await pick("[aria-label=排序依据]", index: 2, count: 3)
        try await pick("[aria-label=排序方向]", index: 0, count: 2)
        try await pick("[aria-label=排序方向]", index: 0, count: 2, cancel: true)
        _ = try await web.evaluateJavaScript("void window.webkit.messageHandlers.settings.postMessage({action:'noteSort',value:'unknown'})")
        for _ in 0..<30 where actions.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(actions, [.noteSort(.filename), .noteDirection(.ascending)])
        actions.removeAll()
        _ = try await web.evaluateJavaScript("document.querySelectorAll('nav button')[4].click()")
        for _ in 0..<40 {
            if try await web.evaluateJavaScript("!!document.querySelector('#new-term')") as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        _ = try await web.evaluateJavaScript("document.querySelector('#new-term').click()")
        for _ in 0..<30 where actions.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(actions, [.glossary("new", nil)])
        actions.removeAll()
        _ = try await web.evaluateJavaScript("document.querySelectorAll('nav button')[5].click()")
        let iconReady = """
            (() => {
                const icon = document.querySelector('.preferences section img');
                return !!icon && icon.src.startsWith('data:image/svg+xml') && icon.complete &&
                    icon.naturalWidth > 0 && icon.width === 64 && icon.height === 64;
            })()
            """
        for _ in 0..<40 {
            if try await web.evaluateJavaScript(iconReady) as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        let aboutIcon = try await web.evaluateJavaScript(iconReady)
        XCTAssertEqual(aboutIcon as? Bool, true)
        let about = try await web.evaluateJavaScript("""
            (() => {
                const section = document.querySelector('.preferences section');
                const buttons = [...section.querySelectorAll('button')];
                if (!section.textContent.includes('V9.8.7 (123)') || section.textContent.includes('Scratch') ||
                    buttons.length !== 2 || buttons[0].textContent !== '复制版本信息') return false;
                buttons[0].click();
                window.webkit.messageHandlers.settings.postMessage({action:'link',value:'scratch'});
                return true;
            })()
            """)
        XCTAssertEqual(about as? Bool, true)
        for _ in 0..<30 where actions.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(actions, [.copyVersion])
        actions.removeAll()
        _ = try await web.evaluateJavaScript("document.querySelectorAll('nav button')[1].click()")
        for _ in 0..<60 {
            if try await web.evaluateJavaScript("!!document.querySelector('#engine')") as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(40))
        }
        try await pick("#engine", index: 2, count: SubtitleEngine.allCases.count)
        let initial = try await web.evaluateJavaScript("""
            (() => {
                const engine = document.querySelector('#engine');
                if (document.body.textContent.includes('AI 服务') || !document.body.textContent.includes('命令行工具')) return 'integration';
                const initial = engine.value;
                window.webkit.messageHandlers.settings.postMessage({ action:'engine', value:'unrecognized' });
                document.querySelectorAll('nav button')[2].click();
                return initial;
            })()
            """)
        XCTAssertEqual(initial as? String, SubtitleEngine.whisper.rawValue)
        for _ in 0..<30 {
            if try await web.evaluateJavaScript("!!document.querySelector('#theme')") as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let appearance = try await web.evaluateJavaScript("""
            document.querySelector('#language').value === 'zh' &&
            document.body.textContent.includes('使用侧栏') && !document.body.textContent.includes('使用 Scratch') &&
            document.querySelectorAll('#theme button').length === 3 &&
            ['family','chinese','weight','lineHeight','direction','width','zoom'].every(id=>document.getElementById(id)) &&
            document.querySelector('#waveform').value === '柱状波形' &&
            document.querySelectorAll('input[type=checkbox]').length === 1 &&
            document.documentElement.classList.contains('dark') &&
            document.querySelector('#size').value === '17' &&
            document.querySelector('#letterSpacing').value === '1.5' &&
            document.querySelector('[aria-label=正文预览]').style.letterSpacing === '1.5px'
            """)
        XCTAssertEqual(appearance as? Bool, true)
        let scrolled = try await web.evaluateJavaScript("""
            (() => {
                const main = document.querySelector('.preferences');
                const top = document.querySelector('nav').getBoundingClientRect().top;
                const width = main.clientWidth;
                main.scrollTop = main.scrollHeight;
                const box = main.getBoundingClientRect();
                return getComputedStyle(main).scrollbarGutter === 'stable' &&
                    getComputedStyle(main, '::-webkit-scrollbar').width === '12px' &&
                    box.top >= 8 && window.innerHeight - box.bottom >= 8 && window.innerWidth - box.right >= 4 &&
                    main.scrollWidth === main.clientWidth &&
                    main.scrollTop > 0 && main.clientWidth === width &&
                    document.querySelector('nav').getBoundingClientRect().top === top;
            })()
            """)
        XCTAssertEqual(scrolled as? Bool, true)
        window.setContentSize(.init(width: 520, height: 400))
        host.layoutSubtreeIfNeeded()
        for _ in 0..<40 {
            if try await web.evaluateJavaScript("window.innerWidth === 520") as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .milliseconds(120))
        _ = try await web.evaluateJavaScript("document.querySelector('#width').scrollIntoView({block:'end'})")
        try await pick("#width", index: 1, count: 5, cancel: true)
        _ = try await web.evaluateJavaScript("document.querySelector('#chinese').scrollIntoView({block:'end'})")
        try await pick("#chinese", index: 0, count: 25, cancel: true)
        _ = try await web.evaluateJavaScript("document.querySelector('#language').scrollIntoView({block:'center'})")
        try await pick("#language", index: 1, count: 2)
        _ = try await web.evaluateJavaScript("document.querySelector('#waveform').scrollIntoView({block:'center'})")
        try await pick("#waveform", index: WaveformStyle.allCases.firstIndex(of: .trace)!, count: WaveformStyle.allCases.count)
        _ = try await web.evaluateJavaScript("""
            window.webkit.messageHandlers.settings.postMessage({action:'language',value:'invalid'});
            window.webkit.messageHandlers.settings.postMessage({action:'waveform',value:'unknown'});
            document.querySelector('[aria-label=增大正文字号]').click();
            document.querySelector('[aria-label=减小字间距]').click();
            const field = document.querySelector('#letterSpacing');
            field.focus();
            Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(field, '2.5');
            field.dispatchEvent(new Event('input', {bubbles:true}));
            field.blur();
            for (const value of [-2, 1.25, 6, 'wrong']) {
              window.webkit.messageHandlers.settings.postMessage({ action:'letterSpacing', value });
            }
            window.webkit.messageHandlers.settings.postMessage({ action:'size', value:99 });
            document.querySelector('header button').click();
            """)
        for _ in 0..<30 where actions.count < 7 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(actions, [.engine(.english), .language(.en), .waveform(.trace), .size(18), .letterSpacing(1), .letterSpacing(2.5), .back])
    }

    func testAppearancePersistenceAndReset() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = ReadingPreferences(defaults: defaults)
        for (key,value) in [("family","serif"),("weight","800"),("lineHeight","2.2"),("width","custom"),
                            ("customWidth","800"),("zoom","115"),("direction","rtl")] {
            prefs.change(key, value: value)
        }
        prefs.change("zoom", value: "500")
        prefs.color(mode: "dark", key: "bg", hex: "#112233")
        prefs.color(mode: "light", key: "bg", hex: "broken")
        let fresh = ReadingPreferences(defaults: defaults)
        XCTAssertEqual(fresh.style, ReadingStyle(family: .serif, weight: 800, lineHeight: 2.2, direction: .rtl,
                                                 width: .custom, customWidth: 800, zoom: 115))
        XCTAssertEqual(fresh.colors, ["dark:bg": "#112233"])
        fresh.change("reset", value: "")
        fresh.color(mode: "dark", key: "reset", hex: "")
        XCTAssertEqual(ReadingPreferences(defaults: defaults).style, ReadingStyle())
        XCTAssertTrue(ReadingPreferences(defaults: defaults).colors.isEmpty)
    }
}

extension ReadingTests {
    func testScratchPresetAndOneTimeMigration() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(try JSONEncoder().encode(ReadingStyle(size: 16)), forKey: "readingAppearance")
        let prefs = ReadingPreferences(defaults: defaults)
        XCTAssertEqual(prefs.style.size, 15)
        XCTAssertEqual(prefs.style.headingSize(1), 33.75)
        XCTAssertEqual(prefs.style.paragraphGap, 13.125)
        XCTAssertEqual(prefs.style.lineHeight, 1.6)
        XCTAssertEqual(prefs.style.columnWidth, 720)
        prefs.setSize(16)
        XCTAssertEqual(ReadingPreferences(defaults: defaults).style.size, 16)
        defaults.removePersistentDomain(forName: suite)
        let custom = ReadingStyle(family: .serif, size: 16)
        defaults.set(try JSONEncoder().encode(custom), forKey: "readingAppearance")
        let saved = ReadingPreferences(defaults: defaults)
        XCTAssertEqual(saved.style, custom)
        saved.change("reset", value: "")
        XCTAssertEqual(saved.style, ReadingStyle())
    }
}
