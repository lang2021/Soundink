import SwiftUI
import WebKit
import XCTest
@testable import SoundCanvas

@MainActor
final class ReadingTests: XCTestCase {
    func testPreferencesClampSnapPersistAndReset() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = ReadingPreferences(defaults: defaults)
        prefs.change {
            $0.size = 38
            $0.zoom = 1
            $0.lineHeight = 2.94
            $0.family = .monospace
            $0.weight = 500
            $0.resize(to: 531)
        }
        XCTAssertEqual(prefs.style.size, 24)
        XCTAssertEqual(prefs.style.lineHeight, 2.5)
        XCTAssertEqual(prefs.style.weight, 600)
        XCTAssertEqual(prefs.style.zoom, 70)
        XCTAssertEqual(prefs.style.maxWidth, 540)
        prefs.change { $0.resize(to: 708) }
        XCTAssertEqual(prefs.style.width, .normal)
        prefs.change { $0.resize(to: 950) }
        XCTAssertEqual(prefs.style.width, .wide)
        prefs.change { $0.resize(to: 4500) }
        XCTAssertEqual(prefs.style.maxWidth, 3840)
        prefs.change { $0.resize(to: 360) }
        XCTAssertEqual(prefs.style.maxWidth, 480)
        XCTAssertEqual(ReadingPreferences(defaults: defaults).style, prefs.style)
        prefs.reset()
        XCTAssertEqual(ReadingPreferences(defaults: defaults).style, ReadingStyle())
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
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = ReadingPreferences(defaults: defaults)
        _ = NSApplication.shared
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 194, height: 335),
                              styleMask: .borderless, backing: .buffered, defer: false)
        var view = TypographyWeb(resource: URL(fileURLWithPath: path), preferences: prefs, dark: true,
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
        try await waitFor("document.querySelectorAll('.setting').length === 8")
        _ = try await web.evaluateJavaScript("""
            document.querySelector('[aria-label="增大字号"]').click();
            document.querySelector('[aria-label="减小行距"]').click();
            const width = document.querySelector('#width');
            width.value='custom'; width.dispatchEvent(new Event('change', {bubbles:true}));
            """)
        try await waitFor("!!document.querySelector('#customWidth') && document.querySelector('#size').value === '17'")
        XCTAssertEqual(prefs.style.size, 17)
        XCTAssertEqual(prefs.style.lineHeight, 1.5)
        XCTAssertEqual(prefs.style.width, .custom)
        _ = try await web.evaluateJavaScript("""
            const field = document.querySelector('#customWidth');
            Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(field, '650');
            field.dispatchEvent(new Event('input', {bubbles:true}));
            """)
        for _ in 0..<30 where prefs.style.customWidth != 650 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(prefs.style.customWidth, 650)
        _ = try await web.evaluateJavaScript("document.querySelector('header button').click()")
        try await waitFor("!document.querySelector('#customWidth')")
        XCTAssertEqual(prefs.style, ReadingStyle())
        view.editor = JournalEditor()
        view.entry = "test"
        window.setContentSize(.init(width: 474, height: 36))
        host.rootView = view
        host.layoutSubtreeIfNeeded()
        try await waitFor("document.querySelectorAll('.format-bar button').length === 19")
        let layout = try await web.evaluateJavaScript("""
            (() => {
              const bar = document.querySelector('.format-bar');
              const buttons = [...bar.querySelectorAll('button')];
              return bar.scrollWidth <= bar.clientWidth && new Set(buttons.map(b => b.getBoundingClientRect().y)).size === 1 &&
                buttons[0].ariaLabel === '粗体' && buttons[18].ariaLabel === '插入表格';
            })()
            """)
        XCTAssertEqual(layout as? Bool, true)
    }
}
