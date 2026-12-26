import SwiftUI
import WebKit
import XCTest
@testable import SoundCanvas

@MainActor
final class ReadingTests: XCTestCase {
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
                  return bar.scrollWidth <= bar.clientWidth && new Set(buttons.map(b => b.getBoundingClientRect().y)).size === 1 &&
                    buttons[0].ariaLabel === '粗体' && buttons[18].ariaLabel === '插入表格' &&
                    buttons.length === 19 && !document.querySelector('select, input, .size-control');
                })()
                """)
            XCTAssertEqual(layout as? Bool, true, "width " + String(width))
        }
    }

    func testDocumentToolsRenderStateAndRejectStaleEntry() async throws {
        _ = NSApplication.shared
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_TEST_SIDEBAR"])
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 144, height: 28),
                              styleMask: .borderless, backing: .buffered, defer: false)
        var actions: [DiaryAction] = []
        func view(_ entry: String, active: Bool, status: SaveStatus) -> DocumentToolsWeb {
            DocumentToolsWeb(resource: URL(filePath: path),
                             state: .init(entry: entry, dark: active, pinned: active, source: active,
                                          finding: active, status: status),
                             perform: { actions.append($0) }, fallback: { XCTFail("WebKit fallback") })
        }
        let host = NSHostingView(rootView: view("one", active: false, status: .saved))
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let web = try XCTUnwrap(webView(in: host))
        func waitFor(_ title: String) async throws {
            for _ in 0..<100 {
                if try await web.evaluateJavaScript("document.querySelector('[role=status]')?.title || ''") as? String == title {
                    return
                }
                try await Task.sleep(for: .milliseconds(30))
            }
            XCTFail(title)
        }
        try await waitFor("所有更改已保存")
        let layout = try await web.evaluateJavaScript("""
            document.querySelectorAll('svg').length === 5 &&
            document.querySelector('[role=group]').scrollWidth === 144 &&
            document.querySelector('[data-action=export]').getBoundingClientRect().right === 144 &&
            document.querySelector('[data-action=pin]').ariaPressed === 'false'
            """)
        XCTAssertEqual(layout as? Bool, true)
        host.rootView = view("two", active: true, status: .dirty)
        host.layoutSubtreeIfNeeded()
        try await waitFor("尚未保存，离开正文时自动保存")
        let active = try await web.evaluateJavaScript("""
            document.documentElement.classList.contains('dark') &&
            document.querySelector('[data-action=pin]').ariaPressed === 'true' &&
            document.querySelector('[data-action=source]').ariaLabel.includes('返回排版')
            """)
        XCTAssertEqual(active as? Bool, true)
        _ = try await web.evaluateJavaScript("""
            const bridge = window.webkit.messageHandlers.documentTools;
            bridge.postMessage({action:'pin', entry:'one'});
            bridge.postMessage({action:'save', entry:'two'});
            document.querySelectorAll('button').forEach(b => b.click());
            """)
        for _ in 0..<50 where actions.count < 4 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(actions, [.pin, .find, .source, .export])
        host.rootView = view("two", active: true, status: .external)
        host.layoutSubtreeIfNeeded()
        try await waitFor("磁盘上的稿件已更新")
        host.rootView = view("two", active: true, status: .failed)
        host.layoutSubtreeIfNeeded()
        try await waitFor("保存失败，草稿已保留")

        host.rootView = view("audio", active: false, status: .unavailable)
        host.layoutSubtreeIfNeeded()
        try await waitFor("稿件尚未生成")
        let disabled = try await web.evaluateJavaScript("""
            document.querySelectorAll('button').forEach(b => b.click());
            window.webkit.messageHandlers.documentTools.postMessage({action:'export', entry:'audio'});
            document.querySelectorAll('button:disabled').length === 4 &&
            document.querySelector('[data-action=export]').getBoundingClientRect().right === 144
            """)
        XCTAssertEqual(disabled as? Bool, true)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(actions, [.pin, .find, .source, .export])
        host.rootView = view("audio", active: false, status: .saved)
        host.layoutSubtreeIfNeeded()
        try await waitFor("所有更改已保存")
        let enabled = try await web.evaluateJavaScript("document.querySelectorAll('button:enabled').length")
        XCTAssertEqual(enabled as? Int, 4)
    }

    func testSettingsNavigationAndEngineSelection() async throws {
        _ = NSApplication.shared
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_TEST_SIDEBAR"])
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 760, height: 550),
                              styleMask: .borderless, backing: .buffered, defer: false)
        let state = SettingsState(engine: SubtitleEngine.whisper.rawValue, dark: true, theme: "深色", scratch: true,
                                  size: 17, letterSpacing: 1.5)
        var actions: [SettingsWeb.Action] = []
        let settings = SettingsWeb(resource: URL(fileURLWithPath: path), state: state,
                                   perform: { actions.append($0) }, fallback: { XCTFail("WebKit fallback") })
        let host = NSHostingView(rootView: settings)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let web = try XCTUnwrap(webView(in: host))
        for _ in 0..<100 {
            if try await web.evaluateJavaScript("!!document.querySelector('#engine')") as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(40))
        }
        let initial = try await web.evaluateJavaScript("""
            (() => {
                const engine = document.querySelector('#engine');
                const initial = engine.value;
                engine.value = engine.options[2].value;
                engine.dispatchEvent(new Event('change', {bubbles:true}));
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
            document.querySelector('#theme') !== null &&
            document.querySelectorAll('input[type=checkbox]').length === 1 &&
            document.documentElement.classList.contains('dark') &&
            document.querySelector('#size').value === '17' &&
            document.querySelector('#letterSpacing').value === '1.5' &&
            document.querySelector('[aria-label=正文预览]').style.letterSpacing === '1.5px'
            """)
        XCTAssertEqual(appearance as? Bool, true)
        _ = try await web.evaluateJavaScript("""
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
        for _ in 0..<30 where actions.count < 5 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(actions, [.engine(.english), .size(18), .letterSpacing(1), .letterSpacing(2.5), .back])
    }
}
