import SwiftUI
import WebKit
import XCTest
@testable import SoundCanvas

@MainActor final class FolderVersionUITests: XCTestCase {
    func testTextComparisonKeepsContextAndMarksOnlyInsertedRemovedLines() {
        let diff = VersionDiffLine.compare("same\nold\nend", "same\nnew\nend")
        XCTAssertEqual(diff.filter { $0.kind == 0 }.map(\.text), ["same", "end"])
        XCTAssertEqual(diff.filter { $0.kind < 0 }.map(\.text), ["old"])
        XCTAssertEqual(diff.filter { $0.kind > 0 }.map(\.text), ["new"])
        let huge = (0..<4000).map(String.init).joined(separator: "\n")
        let bounded = VersionDiffLine.compare(huge, huge + "\nnew")
        XCTAssertEqual(bounded.filter { $0.kind > 0 }.map(\.text), ["new"])
        XCTAssertTrue(bounded.filter { $0.kind < 0 }.isEmpty)
    }
    private func web(_ view: NSView) -> WKWebView? {
        if let view = view as? WKWebView { return view }
        return view.subviews.compactMap(web).first
    }
    private func wait(_ condition: @MainActor () async throws -> Bool) async throws {
        for _ in 0..<100 {
            if try await condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("Version controls did not reach expected state")
        throw Failure("Version UI timed out")
    }
    func testSettingsExposePerLibraryToggleAndRejectStaleRoot() async throws {
        _ = NSApplication.shared
        let resource = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_TEST_SIDEBAR"])
        var actions: [SettingsWeb.Action] = []
        var state = SettingsState(engine: "Whisper", dark: false, theme: "浅色", waveform: "声波", scratch: true, size: 15, letterSpacing: 0)
        state.git = VersionControlState(root: "/test-library", enabled: false)
        func page() -> SettingsWeb {
            SettingsWeb(resource: URL(fileURLWithPath: resource), state: state, perform: { actions.append($0) }, fallback: { XCTFail("Settings fallback") })
        }
        let host = NSHostingView(rootView: page())
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 820, height: 650), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host; defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let view = try XCTUnwrap(web(host))
        try await wait { try await view.evaluateJavaScript("!!document.querySelector('#version-control-title')") as? Bool == true }
        _ = try await view.evaluateJavaScript("document.querySelector('[aria-labelledby=version-control-title] button:last-child').click()")
        try await wait { actions.contains(.gitEnabled(true)) }
        actions = []
        state.git.enabled = true
        host.rootView = page(); host.layoutSubtreeIfNeeded()
        try await wait { try await view.evaluateJavaScript("[...document.querySelectorAll('button')].some(b=>b.textContent.includes('初始化本地版本'))") as? Bool == true }
        _ = try await view.evaluateJavaScript("(()=>{window.webkit.messageHandlers.settings.postMessage({action:'gitEnabled',value:false,root:'/old-library'});return true})()")
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertTrue(actions.isEmpty)
        _ = try await view.evaluateJavaScript("[...document.querySelectorAll('button')].find(b=>b.textContent.includes('初始化本地版本')).click()")
        try await wait { actions.contains(.gitInitialize) }
        state.git.initialized = true; state.git.busy = true
        host.rootView = page(); host.layoutSubtreeIfNeeded()
        try await wait { try await view.evaluateJavaScript("[...document.querySelectorAll('[aria-labelledby=version-control-title] button')].every(b=>b.disabled)") as? Bool == true }
    }
    func testSidebarGitFooterVisibilityBoundsAndCommandGuards() async throws {
        _ = NSApplication.shared
        let resource = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_TEST_SIDEBAR"])
        var state = SidebarState(rows: [], selected: nil, active: nil, dark: false, locked: false, showing: false, query: "", searching: false, focus: 0, listFocus: 0)
        state.git = VersionControlState(root: "/library", enabled: true, initialized: true, count: 2)
        var actions: [SidebarState.Action] = []
        func page() -> ScratchSidebar {
            ScratchSidebar(resource: URL(fileURLWithPath: resource), state: state, perform: { action, _, _ in actions.append(action) }, fallback: { XCTFail("Sidebar fallback") })
        }
        let host = NSHostingView(rootView: page())
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 194, height: 440), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host; defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let view = try XCTUnwrap(web(host))
        try await wait { try await view.evaluateJavaScript("!!document.querySelector('footer button[aria-label=版本管理]')") as? Bool == true }
        let bounds = try await view.evaluateJavaScript("[...document.querySelectorAll('footer button')].every(b=>{const r=b.getBoundingClientRect();return r.left>=0&&r.right<=innerWidth&&r.bottom<=innerHeight})") as? Bool
        XCTAssertEqual(bounds, true)
        _ = try await view.evaluateJavaScript("document.querySelector('footer button[aria-label=版本管理]').click();document.querySelector('footer button[aria-label=提交更改]').click()")
        try await wait { actions == [.versions, .commit] }
        state.git.enabled = false; host.rootView = page(); host.layoutSubtreeIfNeeded()
        try await wait { try await view.evaluateJavaScript("!document.querySelector('footer button[aria-label=版本管理]')&&!!document.querySelector('footer button[aria-label=设置]')") as? Bool == true }
        XCTAssertNil(state.validate(["action": "versions", "value": "", "epoch": state.epoch]))
        XCTAssertNil(state.validate(["action": "commit", "value": "", "epoch": state.epoch]))
        state.git.enabled = true; state.git.count = 0
        XCTAssertNil(state.validate(["action": "commit", "value": "", "epoch": state.epoch]))
    }
    func testNativePanelAndModelCompleteCommitPreviewRestoreWithoutWebRenderer() async throws {
        guard NoteFolder.override != nil else { throw XCTSkip("Requires isolated storage") }
        _ = NSApplication.shared
        let root = Entry.files.temporaryDirectory.appending(path: UUID().uuidString)
        try Entry.files.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? Entry.files.removeItem(at: root) }
        let file = root.appending(path: "a.md")
        try "First".write(to: file, atomically: true, encoding: .utf8)
        try FolderVersions.enable(true, in: root); try FolderVersions.initialize(root)
        let model = FolderVersionModel(); await model.refresh(root: root, ignoring: [])
        model.open()
        let host = NSHostingView(rootView: FolderVersionPanel(model: model, ink: Ink(dark: false), flush: { true }, restored: { _ in }))
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 340, height: 650), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host; defer { window.contentView = nil }; host.layoutSubtreeIfNeeded()
        XCTAssertNil(web(host))
        model.message = "First checkpoint"; model.commit(flush: { true })
        try await wait { !model.info.busy && model.commits.count == 1 }
        let commit = try XCTUnwrap(model.commits.first)
        try "Second".write(to: file, atomically: true, encoding: .utf8)
        await model.refresh(root: root, ignoring: [])
        XCTAssertEqual(model.info.count, 1)
        model.selectCommit(commit.id)
        try await wait { model.historyNotes.count == 1 }
        model.selectNote(try XCTUnwrap(model.historyNotes.first), commit: commit.id, flush: { true })
        try await wait { model.preview != nil }
        XCTAssertEqual(model.preview?.text, "First")
        model.confirming = true
        var restored = false
        model.restore(flush: { true }, completed: { _ in restored = true })
        try await wait { restored && !model.info.busy }
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "First")
        XCTAssertFalse(model.confirming)
        XCTAssertEqual(model.commits.first?.id, commit.id)
    }
}
