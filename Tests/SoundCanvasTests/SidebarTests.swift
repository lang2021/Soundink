import SwiftUI
import WebKit
import XCTest
@testable import SoundCanvas

@MainActor
final class SidebarTests: XCTestCase {
    private func sample(locked: Bool = false, showing: Bool = true, paused: Bool = false, count: Int = 3) -> SidebarState {
        let rows = (1...count).map { i in
            SidebarState.Row(id: "id-\(i)", title: "第\(i)篇 <b>标题</b>",
                             detail: "测试正文", time: "12月26日 18:32", pinned: i == 1)
        }
        return SidebarState(rows: rows, selected: "id-1", active: locked ? "正在听" : (paused ? "已暂停" : nil), dark: true,
                            locked: locked, showing: showing, query: "", searching: false, focus: 1, listFocus: 0)
    }

    func testSidebarFollowsEveryDragWithoutMovingDesktopPointer() throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 440),
                              styleMask: .borderless, backing: .buffered, defer: false)
        let host = NSView(frame: window.contentView!.bounds)
        window.contentView = host
        defer { window.contentView = nil }
        var width = 256.0
        let binding = Binding(get: { width }, set: { width = $0 })
        func split() -> SidebarSplit {
            SidebarSplit(ink: Ink(dark: false), width: width, limit: 426, storedWidth: binding)
        }
        let view = NSHostingView(rootView: split())
        view.sizingOptions = []
        host.addSubview(view)
        func layout() {
            view.rootView = split()
            view.frame = NSRect(x: width - 6, y: 0, width: 12, height: 440)
            view.layoutSubtreeIfNeeded()
        }
        layout()
        func event(_ type: NSEvent.EventType, _ x: Int, clicks: Int = 1) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 220), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: clicks, pressure: 1))
        }
        let grip = try XCTUnwrap(host.hitTest(NSPoint(x: 256, y: 220)) as? ResizeGrip.Grip)
        XCTAssertTrue(grip.acceptsFirstMouse(for: try event(.leftMouseDown, 256)))
        for x in 252...260 {
            XCTAssertTrue(host.hitTest(NSPoint(x: x, y: 220)) === grip)
            grip.mouseMoved(with: try event(.mouseMoved, x))
            XCTAssertEqual(width, 256)
        }
        grip.mouseDown(with: try event(.leftMouseDown, 256))
        for x in [263, 284, 305, 321, 297, 255, 231, 209, 224, 256, 480, 180, 267] {
            grip.mouseDragged(with: try event(.leftMouseDragged, x))
            XCTAssertEqual(width, Double(min(426, max(194, x))))
            layout()
            XCTAssertTrue(host.hitTest(NSPoint(x: width, y: 220)) === grip)
        }
        grip.mouseUp(with: try event(.leftMouseUp, 267))
        grip.mouseMoved(with: try event(.mouseMoved, 250))
        XCTAssertEqual(width, 267)
        grip.mouseDown(with: try event(.leftMouseDown, 267, clicks: 2))
        XCTAssertEqual(width, 256)
    }

    func testOnlyCurrentVisibleEntriesAndKnownCommandsAreAccepted() async {
        let valid: [String: Any] = ["action": "enter", "value": "id-2", "epoch": 0]
        XCTAssertEqual(sample().validate(valid)?.1, "id-2")
        XCTAssertNil(sample(locked: true).validate(valid))
        XCTAssertNil(sample().validate(["action": "enter", "value": "stale", "epoch": 0]))
        XCTAssertNil(sample().validate(["action": "select", "value": "id-1", "epoch": 1]))
        XCTAssertNil(sample().validate(["action": "openPath", "value": "/tmp", "epoch": 0]))
        XCTAssertNil(sample().validate(["action": "newNote", "value": "invalid", "epoch": 0]))
        XCTAssertNil(sample().validate(["action": "newFolder", "value": "../bad", "epoch": 0]))
        XCTAssertNil(sample().validate(["action": "shortcuts", "value": "", "epoch": 0]))
        XCTAssertNil(sample(locked: true).validate(["action": "newFolder", "value": "", "epoch": 0]))
        var folders = sample(showing: false)
        folders.rows.append(.init(id: "散步", title: "散步", detail: "", time: "", pinned: false, expanded: false))
        XCTAssertEqual(folders.validate(["action": "folder", "value": "散步", "epoch": 0])?.0, .folder)
        XCTAssertNil(folders.validate(["action": "folder", "value": "../", "epoch": 0]))
        let move: [String: Any] = ["action": "move", "value": "id-1", "target": "散步", "epoch": 0]
        XCTAssertEqual(folders.validate(move)?.0, .move)
        XCTAssertNil(folders.validate(["action": "move", "value": "散步", "target": "", "epoch": 0]))
        XCTAssertNil(folders.validate(["action": "move", "value": "id-1", "target": "../", "epoch": 0]))
        let folderMenu: [String: Any] = ["action": "folderMenu", "value": "散步", "epoch": 0]
        XCTAssertEqual(folders.validate(folderMenu)?.0, .folderMenu)
        XCTAssertNil(folders.validate(["action": "folderMenu", "value": "id-1", "epoch": 0]))
        XCTAssertNil(folders.validate(["action": "menu", "value": "散步", "epoch": 0]))
        folders.foldersEnabled = false
        XCTAssertNil(folders.validate(folderMenu))
        XCTAssertNil(folders.validate(move))
        XCTAssertNil(folders.validate(["action": "folder", "value": "散步", "epoch": 0]))
        XCTAssertNil(folders.validate(["action": "newFolder", "value": "", "epoch": 0]))
        XCTAssertEqual(folders.validate(["action": "newNote", "value": "", "epoch": 0])?.0, .newNote)
        folders.foldersEnabled = true
        folders.rows[0].movable = false
        XCTAssertNil(folders.validate(move))
        folders.rows[0].movable = true
        folders.recent = true
        XCTAssertNil(folders.validate(move))
        XCTAssertNil(sample().validate(["action": "start", "value": "", "epoch": 0]))
        XCTAssertNil(sample(locked: true).validate(["action": "newNote", "value": "", "epoch": 0]))
        XCTAssertEqual(sample(paused: true).validate(["action": "newNote", "value": "", "epoch": 0])?.0, .newNote)
        XCTAssertNil(sample(showing: false).validate(["action": "query", "value": "test", "epoch": 0]))
    }

    private func webView(in parent: NSView) -> WKWebView? {
        if let web = parent as? WKWebView { return web }
        for child in parent.subviews {
            if let web = webView(in: child) { return web }
        }
        return nil
    }

    func testDragIntoCollapsedFolderWithPointer() async throws {
        _ = NSApplication.shared
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_TEST_SIDEBAR"])
        var state = sample(showing: false)
        state.rows.insert(.init(id: "散步", title: "散步", detail: "", time: "", pinned: false, expanded: false), at: 0)
        state.rows[2].hasRecording = true
        state.count = 3
        var moves = [String]()
        var folderMenu: String?
        let sidebar = ScratchSidebar(resource: URL(fileURLWithPath: path), state: state,
                                     perform: { action, value, anchor in
                                         guard action == .folderMenu, anchor != nil else { return XCTFail("Unexpected click") }
                                         folderMenu = value
                                     },
                                     fallback: { XCTFail("WebKit fallback") },
                                     move: { moves.append($1 + "/" + $0) })
        let host = NSHostingView(rootView: sidebar)
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 212, height: 440),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let web = try XCTUnwrap(webView(in: host))
        for _ in 0..<100 {
            if try await web.evaluateJavaScript("!!document.querySelector('[data-note]')") as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        _ = try await web.evaluateJavaScript("""
            document.querySelector('[data-folder] span').dispatchEvent(
                new MouseEvent('contextmenu', {bubbles:true, button:2, clientX:64, clientY:54}))
            """)
        for _ in 0..<30 where folderMenu == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(folderMenu, "散步")
        let icons = try await web.evaluateJavaScript("""
            [...document.querySelectorAll('[data-note-kind]')].map(e=>e.dataset.noteKind).join() === 'text,recording,text' &&
            !!document.querySelector('[data-folder] svg:nth-of-type(2)')
            """)
        XCTAssertEqual(icons as? Bool, true)
        let count = try await web.evaluateJavaScript("""
            window.fire = (e,type,y) => e.dispatchEvent(new PointerEvent(type, {
              bubbles:true, button:0, isPrimary:true, pointerType:'mouse', clientX:60, clientY:y
            }));
            window.note = document.querySelector('[data-note]');
            window.startY = note.getBoundingClientRect().top + 12;
            window.endY = document.querySelector('[aria-expanded=false][role=button]').getBoundingClientRect().top + 12;
            fire(note,'pointerdown',startY);
            fire(document,'pointermove',startY-10);
            document.querySelector('[data-count]').textContent
            """)
        XCTAssertEqual(count as? String, "3")
        try await Task.sleep(for: .milliseconds(100))
        _ = try await web.evaluateJavaScript("fire(document,'pointermove',endY)")
        try await Task.sleep(for: .milliseconds(100))
        _ = try await web.evaluateJavaScript("fire(document,'pointerup',endY)")
        for _ in 0..<30 where moves.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(moves, ["散步/id-1"])
    }

    func testScrollableNotesKeepHeaderFixed() async throws {
        _ = NSApplication.shared
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_TEST_SIDEBAR"])
        var anchor: SidebarMenuAnchor?
        let sidebar = ScratchSidebar(resource: URL(fileURLWithPath: path), state: sample(count: 100),
                                     perform: { action, value, point in
                                         if action == .menu && value == "id-1" { anchor = point }
                                     }, fallback: { XCTFail("WebKit fallback") })
        let host = NSHostingView(rootView: sidebar)
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 194, height: 440),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let web = try XCTUnwrap(webView(in: host))
        for _ in 0..<100 {
            if try await web.evaluateJavaScript("document.querySelectorAll('[data-entry]').length") as? Int == 100 { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        _ = try await web.evaluateJavaScript("""
            document.querySelector('[data-entry]').dispatchEvent(
              new MouseEvent('contextmenu', {bubbles:true, clientX:125, clientY:96}))
            """)
        for _ in 0..<30 where anchor == nil { try await Task.sleep(for: .milliseconds(20)) }
        let position = try XCTUnwrap(anchor)
        XCTAssertEqual(position.click.x - position.windowFrame.minX, 125, accuracy: 1)
        XCTAssertEqual(position.windowFrame.maxY - position.click.y, 96, accuracy: 1)
        let result = try await web.evaluateJavaScript("""
            (() => {
                const list = document.querySelector('.entries'), field = document.querySelector('input');
                const top = field.getBoundingClientRect().top;
                const style = getComputedStyle(list);
                if (style.overflowY !== 'auto' || style.scrollbarWidth === 'none') return 'hidden';
                const bar = getComputedStyle(list, '::-webkit-scrollbar');
                const thumb = getComputedStyle(list, '::-webkit-scrollbar-thumb');
                if (bar.width !== '12px' || thumb.borderLeftWidth !== '4px' ||
                    thumb.borderRightWidth !== '4px' || thumb.backgroundClip !== 'padding-box') return 'width';
                const footer = document.querySelector('footer');
                const edge = footer.getBoundingClientRect().top;
                if (getComputedStyle(footer).borderTopWidth !== '1px' ||
                    list.getBoundingClientRect().bottom !== edge || footer.querySelectorAll('button').length !== 1) return 'footer';
                if (footer.textContent.trim() || footer.querySelectorAll('button svg').length !== 1) return 'labels';
                if (!footer.querySelector('[aria-label=设置][data-hint]') ||
                    !document.querySelector('header button[aria-label^=新建笔记][data-hint]')) return 'missing hint';
                const settings = footer.querySelector('[aria-label=设置]').getBoundingClientRect();
                if (list.getBoundingClientRect().bottom + 8 > settings.top) return 'overlap';
                if (getComputedStyle(document.documentElement).colorScheme !== 'dark') return 'theme';
                list.scrollTop = list.scrollHeight;
                if (!list.scrollTop || list.scrollWidth > list.clientWidth) return 'overflow';
                if (field.getBoundingClientRect().top !== top) return 'header';
                if (footer.getBoundingClientRect().top !== edge) return 'moved';
                if (list.lastElementChild.getBoundingClientRect().bottom > list.getBoundingClientRect().bottom + 1) return 'last';
                return 'ok';
            })()
            """)
        XCTAssertEqual(result as? String, "ok")
        var recent = sidebar
        recent.state.recent = true
        recent.state.language = .en
        host.rootView = recent
        for _ in 0..<50 {
            if try await web.evaluateJavaScript("document.documentElement.lang === 'en'") as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let english = try await web.evaluateJavaScript("""
            (() => {
                const header = document.querySelector('header');
                const button = document.querySelector('[aria-label=Settings]');
                const box = button.getBoundingClientRect();
                return header.textContent.includes('Recent') && header.scrollWidth <= header.clientWidth &&
                    header.querySelector('[data-count]').textContent === '100' &&
                    !button.closest('footer').textContent.trim() && box.width === 28 && box.height === 28 &&
                    window.innerHeight - box.bottom === 10 && window.innerWidth - box.right === 12 &&
                    document.querySelector('footer').scrollWidth <= window.innerWidth &&
                    !document.querySelector('[aria-label=Shortcuts]') &&
                    document.querySelector('[aria-label="New Note or Folder"]') !== null &&
                    document.querySelector('.entries').getBoundingClientRect().bottom <= box.top - 8 &&
                    document.querySelector('[data-entry]').textContent.includes('标题');
            })()
            """)
        XCTAssertEqual(english as? Bool, true)
    }

    func testBundledComponentsAndComposition() async throws {
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_TEST_SIDEBAR"],
                                 "请用 script/quality_gate.sh 构建并测试侧栏")
        _ = NSApplication.shared
        var events: [String] = []
        var failed = false
        var state = sample()
        state.rows[0] = .init(id: "id-1", title: String(repeating: "长标题", count: 12),
                              detail: String(repeating: "正文摘要", count: 20),
                              time: "12月26日 18:32", pinned: true)
        state.rows[1] = .init(id: "id-2", title: "笔记", detail: String(repeating: "abc", count: 30),
                              time: String(repeating: "long-name", count: 10) + ".md", pinned: false, depth: 2)
        let sidebar = ScratchSidebar(resource: URL(fileURLWithPath: path), state: state,
                                     perform: { action, value, _ in events.append(action.rawValue + value) }, fallback: { failed = true })
        let host = NSHostingView(rootView: sidebar)
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 194, height: 440),
                              styleMask: .titled, backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let web = try XCTUnwrap(webView(in: host))
        for _ in 0..<100 {
            if failed { break }
            let count = try? await web.evaluateJavaScript("document.querySelectorAll('[data-entry]').length")
            if count as? Int == 3 { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertFalse(failed)
        let selected = try await web.evaluateJavaScript("""
            (() => {
              const rows = document.querySelectorAll('[data-entry]');
              rows[0].dispatchEvent(new MouseEvent('click',{bubbles:true,metaKey:true}));
              rows[2].dispatchEvent(new MouseEvent('click',{bubbles:true,shiftKey:true}));
              return true;
            })()
            """)
        XCTAssertEqual(selected as? Bool, true)
        try await Task.sleep(for: .milliseconds(60))
        let chosen = try await web.evaluateJavaScript("document.querySelectorAll('[data-current=true]').length")
        XCTAssertEqual(chosen as? Int, 3)
        for width in [194, 320, 194] {
            window.setContentSize(NSSize(width: width, height: 440))
            host.layoutSubtreeIfNeeded()
            let bounds = try await web.evaluateJavaScript("""
                [...document.querySelectorAll('[aria-current=true]')].map(row => {
                    const limit = row.getBoundingClientRect().right - parseFloat(getComputedStyle(row).paddingRight);
                    const line = row.lastElementChild;
                    return line.scrollWidth <= line.clientWidth && line.querySelector('p').clientHeight <= 20 &&
                        [...line.children].every(child => child.getBoundingClientRect().right <= limit + 0.5 &&
                            child.clientWidth > 0 && getComputedStyle(child).textOverflow === 'ellipsis');
                })
                """)
            XCTAssertEqual(bounds as? [Bool], [true, true, true], "width: \(width)")
        }
        let result = try await web.evaluateJavaScript("""
            (() => {
                const field = document.querySelector('input');
                const list = document.querySelector('.entries');
                const rows = document.querySelectorAll('[data-entry] [role=button]');
                if (!field || !list || rows.length !== 3) return 'missing';
                if (!document.documentElement.classList.contains('dark') ||
                    list.scrollWidth !== list.clientWidth || list.querySelector('b')) return 'layout';
                field.dispatchEvent(new KeyboardEvent('keydown', {key:'Enter', isComposing:true, bubbles:true}));
                field.dispatchEvent(new KeyboardEvent('keydown', {key:'ArrowDown', isComposing:true, bubbles:true}));
                field.dispatchEvent(new KeyboardEvent('keydown', {key:'Escape', isComposing:true, bubbles:true}));
                rows[1].click();
                rows[2].dispatchEvent(new KeyboardEvent('keydown', {key:'Enter', bubbles:true}));
                document.querySelector('[aria-label="新建笔记或文件夹"]').dispatchEvent(
                    new PointerEvent("pointerdown", {bubbles:true,button:0}));
                return 'ok';
            })()
            """)
        XCTAssertEqual(result as? String, "ok")
        try await Task.sleep(for: .milliseconds(140))
        XCTAssertEqual(events, ["selectid-2", "enterid-3"])
        let menu = try await web.evaluateJavaScript("""
            (() => {
                const trigger = document.querySelector('header [aria-haspopup=menu]').getBoundingClientRect();
                const box = document.querySelector('[role=menu]').getBoundingClientRect();
                const options = document.querySelectorAll('[role=menuitem]');
                return options.length === 2 && options[0].textContent.includes('新建笔记') &&
                    options[1].textContent.includes('新建文件夹') && box.top >= trigger.bottom &&
                    box.left >= 0 && box.right <= window.innerWidth;
            })()
            """)
        XCTAssertEqual(menu as? Bool, true)
        _ = try await web.evaluateJavaScript("window.dispatchEvent(new Event('blur'))")
        try await Task.sleep(for: .milliseconds(80))
        let closed = try await web.evaluateJavaScript("!document.querySelector('[role=menu]')")
        XCTAssertEqual(closed as? Bool, true)
        XCTAssertEqual(events.count, 2)
        _ = try await web.evaluateJavaScript("""
            document.querySelector('header [aria-haspopup=menu]').dispatchEvent(
                new PointerEvent("pointerdown",{bubbles:true,button:0}))
            """)
        try await Task.sleep(for: .milliseconds(100))
        _ = try await web.evaluateJavaScript("document.querySelectorAll('[role=menuitem]')[0].click()")
        for _ in 0..<30 where events.count < 3 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(events, ["selectid-2", "enterid-3", "newNote"])
        XCTAssertFalse(failed)
        var changed = sidebar
        changed.state = sample(locked: true)
        host.rootView = changed
        for _ in 0..<40 {
            if try await web.evaluateJavaScript("document.querySelector('[data-active=true]') !== null") as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        let recording = try await web.evaluateJavaScript("""
            document.querySelectorAll('[data-entry]').length === 3 &&
            document.querySelector('[data-active=true]').textContent.includes('正在听') &&
            document.querySelectorAll('[data-entry][inert]').length === 3 &&
            Number(getComputedStyle(document.querySelector('[data-active=false]')).opacity) < 0.6 &&
            Number(getComputedStyle(document.querySelector('[data-active=true]')).opacity) === 1 &&
            document.querySelector('[aria-label="新建笔记或文件夹"]').disabled
            """)
        XCTAssertEqual(recording as? Bool, true)

        changed.state = sample(paused: true)
        host.rootView = changed
        for _ in 0..<40 {
            if try await web.evaluateJavaScript("document.querySelector('[data-active=true]')?.textContent.includes('已暂停')") as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        let unlocked = try await web.evaluateJavaScript("""
            document.querySelector('[data-active=true]').textContent.includes('已暂停') &&
            !document.querySelector('[data-entry][inert]') &&
            !document.querySelector('[aria-label="新建笔记或文件夹"]').disabled &&
            Number(getComputedStyle(document.querySelector('[data-active=false]')).opacity) === 1
            """)
        XCTAssertEqual(unlocked as? Bool, true)
        _ = try await web.evaluateJavaScript("document.querySelector('[data-entry=\"1\"] [role=button]').click()")
        for _ in 0..<30 where events.count < 4 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(events.last, "selectid-2")
        _ = try await web.evaluateJavaScript("document.querySelector('[aria-label=切换到最近打开]').click()")
        for _ in 0..<30 where events.count < 5 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(events.last, "mode")
        _ = try await web.evaluateJavaScript("""
            document.querySelector('header [aria-haspopup=menu]').dispatchEvent(
                new KeyboardEvent('keydown',{key:'Enter',bubbles:true}))
            """)
        try await Task.sleep(for: .milliseconds(100))
        _ = try await web.evaluateJavaScript("document.querySelectorAll('[role=menuitem]')[1].click()")
        for _ in 0..<30 where events.count < 6 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(events.last, "newFolder")
        _ = try await web.evaluateJavaScript("document.querySelector('[aria-label=设置]').click()")
        for _ in 0..<30 where events.count < 7 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(events.last, "settings")
        web.navigationDelegate?.webViewWebContentProcessDidTerminate?(web)
        XCTAssertTrue(failed)
    }

    func testEnterBeforeAttachmentFocusesNewManuscript() async throws {
        _ = NSApplication.shared
        let scroll = ManuscriptTextView.scrollableTextView()
        let text = try XCTUnwrap(scroll.documentView as? ManuscriptTextView)
        text.isEditable = false
        text.isSelectable = true
        text.requestFocus()
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 600, height: 400),
                              styleMask: .titled, backing: .buffered, defer: false)
        window.contentView = scroll
        XCTAssertTrue(window.firstResponder === text)
        window.contentView = nil
    }

    func testMissingResourceFallsBack() async throws {
        _ = NSApplication.shared
        var fallback = false
        let sidebar = ScratchSidebar(resource: nil, state: sample(), perform: { _, _, _ in XCTFail() },
                                     fallback: { fallback = true })
        let host = NSHostingView(rootView: sidebar)
        host.frame = NSRect(x: 0, y: 0, width: 256, height: 440)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(fallback)
        withExtendedLifetime(host) {}
    }
}

extension SidebarTests {
    func testMenuFollowsClickAndOpensAboveBottomEdge() {
        _ = NSApplication.shared
        let frame = CGRect(x: -950, y: 120, width: 850, height: 550)
        let size = CGSize(width: 180, height: 112)
        let top = SidebarMenuAnchor(click: CGPoint(x: -848, y: 570), windowFrame: frame)
        XCTAssertEqual(top.origin(for: size), CGPoint(x: -843, y: 567))
        let bottom = SidebarMenuAnchor(click: CGPoint(x: -120, y: 132), windowFrame: frame)
        XCTAssertEqual(bottom.origin(for: size), CGPoint(x: -305, y: 247))
        var requests = 0
        var pins = 0
        var copies = 0
        var renames = 0
        let menu = SidebarMenu(pin: { pins += 1 }, rename: { renames += 1 }, copy: { copies += 1 }, trash: { requests += 1 })
        let folder = menu.items(pinned: true, canCopy: true, canTrash: false, folder: true)
        XCTAssertEqual(folder.items[0].title, InterfaceLanguage.current("取消置顶", "Unpin"))
        XCTAssertEqual(folder.items[1].title, InterfaceLanguage.current("重命名…", "Rename…"))
        XCTAssertFalse(folder.items[1].isEnabled)
        XCTAssertEqual(folder.items[2].title, InterfaceLanguage.current("复制文件夹路径", "Copy folder path"))
        XCTAssertFalse(folder.items[4].isEnabled)
        folder.performActionForItem(at: 0)
        folder.performActionForItem(at: 2)
        XCTAssertEqual(pins, 1)
        XCTAssertEqual(copies, 1)
        let items = menu.items(pinned: false, canCopy: true, canTrash: true)
        XCTAssertEqual(items.items.count, 5)
        XCTAssertTrue(items.items[3].isSeparatorItem)
        items.performActionForItem(at: 1)
        XCTAssertEqual(renames, 1)
        items.performActionForItem(at: 4)
        XCTAssertEqual(requests, 1)
        XCTAssertEqual(menu.items(pinned: true, canCopy: false, canTrash: false).items.last?.isEnabled, false)
    }
}
