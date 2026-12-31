import SwiftUI
import WebKit
import XCTest

@testable import SoundCanvas

@MainActor
final class ReferenceEditorTests: XCTestCase {
  @MainActor private final class Fixture {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let editor = JournalEditor()
    let find = PageSearch()
    let window: NSWindow
    let host: NSHostingView<HybridEditor>
    let web: WKWebView
    private(set) var readyTime = 0.0
    private let savedClipboard: [[(NSPasteboard.PasteboardType, Data)]]

    init(_ source: String = "Alpha Beta", onTerm: @escaping (String)->Void = {_ in}) async throws {
      let started = Date()
      let resource = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_TEST_SIDEBAR"])
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let file = folder.appending(path: "clipboard.md")
      try source.write(to: file, atomically: true, encoding: .utf8)
      let entry = try Entry.openedMarkdown(file)
      try editor.open(entry, root: folder)
      window = NSWindow(
        contentRect: .init(x: 0, y: 0, width: 700, height: 500),
        styleMask: [.titled,.closable], backing: .buffered, defer: false)
      host = NSHostingView(
        rootView: HybridEditor(
          resource: URL(fileURLWithPath: resource).deletingLastPathComponent().appending(
            path: "reference/production.html"),
          editor: editor, find: find, entry: entry.id, dark: false, reading: ReadingStyle(),
          liveWidth: nil,
          leave: {}, back: {}, fallback: { XCTFail("Unexpected native fallback") }, addTerm:onTerm))
      window.isReleasedWhenClosed = false
      window.contentView = host
      window.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps:true)
      host.layoutSubtreeIfNeeded()
      func locate(_ view: NSView) -> WKWebView? {
        if let web = view as? WKWebView { return web }
        return view.subviews.compactMap(locate).first
      }
      web = try XCTUnwrap(locate(host))
      savedClipboard =
        NSPasteboard.general.pasteboardItems?.map { item in
          item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        } ?? []
      try await until(
        "return !!document.querySelector('.ProseMirror')?.editor && editor.state.doc.content.size > 2 && window.referenceState?.().loading === false"
      )
      if ProcessInfo.processInfo.environment["SOUNDINK_TABLE_BENCH"] != nil {
        _ = try await web.takeSnapshot(configuration: nil)
      }
      readyTime = Date().timeIntervalSince(started)
      _ = try await js("editor.commands.focus()")
      window.makeFirstResponder(web)
      try await Task.sleep(for: .milliseconds(600))
    }

    func show(_ id: String, style: ReadingStyle = ReadingStyle(), dark: Bool = false) {
      host.rootView = HybridEditor(resource: host.rootView.resource,
        editor: editor, find: find, entry: id, dark: dark, reading: style, liveWidth:nil,
        leave:{},back:{},fallback:{XCTFail("Unexpected native fallback")})
    }

    func close() {
      window.orderOut(nil)
      window.contentView = nil
      NSPasteboard.general.clearContents()
      NSPasteboard.general.writeObjects(
        savedClipboard.map { values in
          let item = NSPasteboardItem()
          for (type, data) in values { item.setData(data, forType: type) }
          return item
        })
      try? FileManager.default.removeItem(at: folder)
    }

    func js(_ script: String, _ args: [String: Any] = [:]) async throws -> Any? {
      try await web.callAsyncJavaScript(
        "const editor = document.querySelector('.ProseMirror')?.editor; " + script,
        arguments: args, in: nil, contentWorld: .page)
    }

    func until(_ script: String, _ args: [String: Any] = [:]) async throws {
      for _ in 0..<100 {
        if try await js(script, args) as? Bool == true { return }
        try await Task.sleep(for: .milliseconds(20))
      }
      XCTFail("Timed out waiting for " + script)
      throw Failure("Clipboard condition timed out")
    }

    func draft(_ expected: String) async throws {
      for _ in 0..<100 {
        if editor.draft == expected { return }
        try await Task.sleep(for: .milliseconds(20))
      }
      XCTAssertEqual(editor.draft, expected)
    }

    func select(_ needle: String) async throws {
      let found = try await js(
        """
        let found = false;
        editor.state.doc.descendants((node, pos) => {
            if (!found && node.isText && node.text.includes(needle)) {
                const from = pos + node.text.indexOf(needle);
                editor.commands.setTextSelection({from, to: from + needle.length});
                found = true;
            }
        });
        return found;
        """, ["needle": needle])
      XCTAssertEqual(found as? Bool, true)
    }

    func command(_ action: String) {
      XCTAssertTrue(find.rich?.performEditingCommand(action) == true)
    }

    func setClipboard(_ text: String) {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(text, forType: .string)
    }

    func waitForClipboard(_ text: String) async throws {
      for _ in 0..<100 {
        if NSPasteboard.general.string(forType: .string) == text { return }
        try await Task.sleep(for: .milliseconds(20))
      }
      XCTAssertEqual(NSPasteboard.general.string(forType: .string), text)
    }
  }

  func testImmediateCutPasteWaitsForClipboardWrite() async throws {
    let f = try await Fixture()
    defer { f.close() }
    _ = try await f.js(
      "const original = window.manuscriptEditingCommand; window.manuscriptEditingCommand = async c => { await new Promise(resolve => setTimeout(resolve,40)); return original(c) }"
    )
    try await f.select("Alpha")
    f.setClipboard("STALE")
    f.command("cut")
    f.command("paste")
    try await f.until(
      "return editor.state.doc.textContent === 'Alpha Beta' && editor.state.selection.empty")
    XCTAssertEqual(NSPasteboard.general.string(forType: .string), "Alpha")
    f.command("undo")
    try await f.until("return editor.state.doc.textContent === ' Beta'")
    f.command("undo")
    try await f.until("return editor.state.doc.textContent === 'Alpha Beta'")
  }

  func testCutSelectAllPasteMaintainsCommandOrder() async throws {
    let f = try await Fixture()
    defer { f.close() }
    _ = try await f.js(
      "const original = window.manuscriptEditingCommand; window.manuscriptEditingCommand = async c => { await new Promise(resolve => setTimeout(resolve,30)); return original(c) }"
    )
    try await f.select("Alpha")
    f.setClipboard("STALE")
    f.command("cut")
    f.command("selectAll")
    f.command("paste")
    try await f.until(
      "return editor.state.doc.textContent === 'Alpha' && editor.state.selection.empty")
    XCTAssertEqual(NSPasteboard.general.string(forType: .string), "Alpha")
  }

  func testWholeAndPartialTablesCopyRectangularValues() async throws {
    let f = try await Fixture("| A | B |\n| --- | --- |\n| 北极星 | Beta |\n| Gamma | Delta |")
    defer { f.close() }
    for (anchor, head, text) in [
      (0, 5, "A\tB\n北极星\tBeta\nGamma\tDelta"), (5, 0, "A\tB\n北极星\tBeta\nGamma\tDelta"),
      (2, 3, "北极星\tBeta"), (2, 4, "北极星\nGamma"),
    ] {
      _ = try await f.js(
        "const cells=[];editor.state.doc.descendants((node,pos)=>{if(['tableCell','tableHeader'].includes(node.type.name))cells.push(pos)}); editor.commands.setCellSelection({anchorCell:cells[anchor],headCell:cells[head]})",
        ["anchor": anchor, "head": head])
      f.setClipboard("OLD")
      f.command("copy")
      try await f.waitForClipboard(text)
      XCTAssertTrue(NSPasteboard.general.string(forType: .html)?.contains("<table") == true)
    }
    f.command("selectAll")
    f.command("copy")
    try await f.waitForClipboard("A\tB\n北极星\tBeta\nGamma\tDelta")
  }

  func testCutCommitRejectsAChangedSelection() async throws {
    let f = try await Fixture()
    defer { f.close() }
    try await f.select("Alpha")
    _ = try await f.js(
      """
      const original = window.manuscriptEditingCommand;
      window.manuscriptEditingCommand = c => {
          const result = original(c);
          if (c.action === 'cut') editor.commands.setTextSelection({from:7,to:11});
          if (c.action === 'commitCut') window.cutRejected = result.applied === false;
          return result;
      };
      """)
    f.command("cut")
    try await f.until(
      "return window.cutRejected === true && editor.state.doc.textContent === 'Alpha Beta'")
    XCTAssertEqual(NSPasteboard.general.string(forType: .string), "Alpha")
  }

  func testCodeClipboardCopiesRawTextAndRoundTrips() async throws {
    let f = try await Fixture("```swift\nlet alpha = 1\n\tlet beta = 2\n```")
    defer { f.close() }
    try await f.select("alpha")
    f.command("copy")
    try await f.waitForClipboard("alpha")
    try await f.select("beta")
    f.command("paste")
    try await f.until("return editor.state.doc.textContent === 'let alpha = 1\\n\\tlet alpha = 2'")
    f.command("undo")
    try await f.until("return editor.state.doc.textContent === 'let alpha = 1\\n\\tlet beta = 2'")
    try await f.select("let alpha = 1\n\tlet beta = 2")
    f.command("copy")
    try await f.waitForClipboard("let alpha = 1\n\tlet beta = 2")
  }

  func testBodyScrollbarUsesLegacyDimensionsAndNativeDrag() async throws {
    let source = (1...100).map { "Paragraph \($0) with enough text to scroll." }.joined(separator:"\n\n")
    let f = try await Fixture(source)
    defer { f.close() }
    _ = try await f.js("editor.commands.blur(); document.activeElement?.blur(); document.querySelector('[data-editor-scroll]').scrollTop=0")
    try await Task.sleep(for:.milliseconds(150))
    func capture(_ name:String) async throws {
      guard let directory=ProcessInfo.processInfo.environment["SOUNDINK_TEST_SCROLLBAR_EVIDENCE"] else { return }
      let image=try await f.web.takeSnapshot(configuration:nil)
      let bitmap=try XCTUnwrap(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
      let png=try XCTUnwrap(bitmap.representation(using:.png,properties:[:]))
      try FileManager.default.createDirectory(atPath:directory,withIntermediateDirectories:true)
      try png.write(to:URL(fileURLWithPath:directory).appending(path:name+".png"))
    }
    for dark in [false,true] {
      f.show(f.host.rootView.entry,dark:dark)
      try await f.until("return document.documentElement.classList.contains('dark')===dark",["dark":dark])
      let metrics = try await f.js("""
        const s=document.querySelector('[data-editor-scroll]');
        const track=getComputedStyle(s,'::-webkit-scrollbar');
        const thumb=getComputedStyle(s,'::-webkit-scrollbar-thumb');
        return {width:track.width,border:thumb.borderLeftWidth,min:thumb.minHeight,
          clip:thumb.backgroundClip,color:thumb.backgroundColor,
          scrollable:s.scrollHeight>s.clientHeight};
        """,["dark":dark]) as? [String:Any]
      XCTAssertEqual(metrics?["width"] as? String,"12px")
      XCTAssertEqual(metrics?["border"] as? String,"4px")
      XCTAssertEqual(metrics?["min"] as? String,"32px")
      XCTAssertEqual(metrics?["clip"] as? String,"padding-box")
      XCTAssertNotEqual(metrics?["color"] as? String,"rgba(0, 0, 0, 0)")
      XCTAssertEqual(metrics?["scrollable"] as? Bool,true)
      try await Task.sleep(for:.milliseconds(80))
      try await capture(dark ? "dark-idle" : "light-idle")
    }
    f.show(f.host.rootView.entry)
    try await f.until("return !document.documentElement.classList.contains('dark')")
    for viewport in [1100.0,700.0] {
      f.window.setContentSize(NSSize(width:viewport,height:500))
      f.host.layoutSubtreeIfNeeded()
      try await f.until("""
        if(Math.abs(innerWidth-viewport)>1) return false;
        const s=document.querySelector('[data-editor-scroll]'),r=s.getBoundingClientRect();
        const handle=document.querySelector('[aria-label="Resize editor width (right)"]');
        if(!handle) return s.clientWidth<=parseFloat(getComputedStyle(document.querySelector('.ProseMirror')).maxWidth);
        const overlay=handle.parentElement.getBoundingClientRect();
        return overlay.right<=r.right-12 && getComputedStyle(handle.parentElement).overflowX==='hidden';
        """,["viewport":viewport])
    }
    let rectValue = try await f.js("""
      const s=document.querySelector('[data-editor-scroll]');s.scrollTop=0;
      const r=s.getBoundingClientRect();return {x:r.right-6,y:r.top+14};
      """)
    let rect = try XCTUnwrap(rectValue as? [String:Double])
    let start=f.web.convert(NSPoint(x:rect["x"]!,y:f.web.isFlipped ? rect["y"]! : f.web.bounds.height-rect["y"]!),to:nil)
    let content=try XCTUnwrap(f.window.contentView)
    XCTAssertTrue(content.hitTest(content.convert(start,from:nil)) === f.web,
      "The native scrollbar lane must reach WebKit")
    // XCTest does not activate NSApplication. NSWindow may discard its synthetic
    // input as an inactive-window click; exercise WebKit's native responders.
    func mouse(_ type:NSEvent.EventType,_ point:NSPoint) throws {
      let event=try XCTUnwrap(NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],
        timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:f.window.windowNumber,
        context:nil,eventNumber:0,clickCount:1,pressure:type == .leftMouseUp ? 0 : 1))
      switch type {
      case .mouseMoved: f.web.mouseMoved(with:event)
      case .leftMouseDown: f.web.mouseDown(with:event)
      case .leftMouseDragged: f.web.mouseDragged(with:event)
      case .leftMouseUp: f.web.mouseUp(with:event)
      default: break
      }
    }
    try mouse(.mouseMoved,start)
    try await Task.sleep(for:.milliseconds(100))
    try await capture("light-hover")
    try mouse(.leftMouseDown,start)
    try await Task.sleep(for:.milliseconds(80))
    let pressedTop=try await f.js("return document.querySelector('[data-editor-scroll]').scrollTop") as? Double
    XCTAssertEqual(pressedTop,0,"Press the thumb, not the page track")
    for step in 1...8 {
      try mouse(.leftMouseDragged,NSPoint(x:start.x,y:start.y-Double(step)*12))
      try await Task.sleep(for:.milliseconds(25))
    }
    try await capture("light-drag")
    try mouse(.leftMouseUp,NSPoint(x:start.x,y:start.y-96))
    try await f.until("return document.querySelector('[data-editor-scroll]').scrollTop>100")
    let width=try await f.js("return document.querySelector('.ProseMirror').getBoundingClientRect().width") as? Double
    _ = try await f.js("const s=document.querySelector('[data-editor-scroll]');s.scrollTop=s.scrollHeight")
    try await f.until("const s=document.querySelector('[data-editor-scroll]');return Math.abs(s.scrollHeight-s.clientHeight-s.scrollTop)<2")
    _ = try await f.js("editor.commands.setContent('<p>Short note</p>',{emitUpdate:false})")
    try await f.until("const s=document.querySelector('[data-editor-scroll]');return s.scrollHeight===s.clientHeight")
    let shortWidth=try await f.js("return document.querySelector('.ProseMirror').getBoundingClientRect().width") as? Double
    XCTAssertEqual(width,shortWidth,"Scrollbar appearance must not shift manuscript width")
    XCTAssertFalse(f.editor.dirty)
  }

  func testOriginalCoreAppearanceAndNoDuplicateHeader() async throws {
    let f = try await Fixture("# Title\n\n- First\n  - Nested\n\n> Quote\n\n`code` and [link](https://example.com)")
    defer { f.close() }
    try await f.until("return document.querySelector('[data-format-bar]') !== null && document.querySelector('.ProseMirror ul ul') !== null")
    let size = try await f.js("return getComputedStyle(document.querySelector('.ProseMirror')).fontSize") as? String
    XCTAssertEqual(size,"15px")
    let hidden = try await f.js("return getComputedStyle(document.querySelector('[data-tauri-drag-region]')).display") as? String
    XCTAssertEqual(hidden,"none")
    XCTAssertFalse(f.editor.dirty)
  }

  func testSafeEditSaveRevisionAndReopen() async throws {
    let f = try await Fixture("# Template\n\nBody")
    defer { f.close() }
    _ = try await f.js("editor.commands.insertContentAt(editor.state.doc.content.size-1,' updated')")
    try await f.until("return editor.state.doc.textContent.includes('updated')")
    for _ in 0..<100 { if f.editor.dirty { break }; try await Task.sleep(for:.milliseconds(20)) }
    let diagnostic = try await f.js("return window.referenceState()")
    XCTAssertTrue(f.editor.dirty, String(describing: diagnostic))
    try f.editor.save()
    let entry = try Entry.openedMarkdown(f.folder.appending(path:"clipboard.md"))
    try f.editor.open(entry,root:f.folder)
    XCTAssertTrue(f.editor.displayedText?.contains("Body updated") == true)
  }

  func testUnsafeSerializationBlocksStorageUntilUndo() async throws {
    let source = "# Title\n\n[`literal`](https://example.com/target)\n\nBody"
    let f = try await Fixture(source)
    defer { f.close() }
    _ = try await f.js("editor.storage.markdown.manager.serialize=()=>'Injected serialization failure'")
    _ = try await f.js("editor.commands.insertContentAt(editor.state.doc.content.size-1,' updated')")
    for _ in 0..<100 { if f.editor.representationError != nil { break }; try await Task.sleep(for:.milliseconds(20)) }
    XCTAssertNotNil(f.editor.representationError)
    XCTAssertThrowsError(try f.editor.save())
    XCTAssertEqual(try String(contentsOf:f.folder.appending(path:"clipboard.md"),encoding:.utf8),source)
    f.command("undo")
    for _ in 0..<100 { if f.editor.representationError == nil { break }; try await Task.sleep(for:.milliseconds(20)) }
    XCTAssertNil(f.editor.representationError)
  }

  func testFocusNewNoteStartsAfterTemplate() async throws {
    let f = try await Fixture("# Template")
    defer { f.close() }
    f.find.rich?.focus(body:true)
    try await f.until("return editor.state.doc.childCount === 2 && editor.state.selection.$from.parent.type.name === 'paragraph'")
  }

  func testSwitchClearsUndoAndRejectsStaleDraft() async throws {
    let f = try await Fixture("First note")
    defer { f.close() }
    _ = try await f.js("editor.commands.insertContentAt(1,'Edited ')")
    for _ in 0..<100 { if f.editor.dirty { break }; try await Task.sleep(for:.milliseconds(20)) }
    try f.editor.save()
    let file=f.folder.appending(path:"second.md")
    try "Second note".write(to:file,atomically:true,encoding:.utf8)
    let entry=try Entry.openedMarkdown(file)
    try f.editor.open(entry,root:f.folder)
    f.show(entry.id)
    try await f.until("return editor.state.doc.textContent === 'Second note' && window.referenceState().loading === false")
    _ = try await f.js("window.webkit.messageHandlers.manuscript.postMessage({action:'change',text:'STALE',generation:1})")
    try await Task.sleep(for:.milliseconds(100))
    XCTAssertFalse(f.editor.dirty)
    f.command("undo")
    try await f.until("return editor.state.doc.textContent === 'Second note'")
    XCTAssertFalse(f.editor.dirty)
  }

  func testFontsDiagramAndLocalImageUseOriginalCore() async throws {
    let f=try await Fixture("# Fonts\n\n```mermaid\nflowchart LR\nA --> B\n```\n\n![local](pixel.png)")
    defer {f.close()}
    let pixel=Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==")!
    try pixel.write(to:f.folder.appending(path:"pixel.png"))
    _ = try await f.js("const i=document.querySelector('.ProseMirror img');i.src=i.src+'&retry=1'")
    try await f.until("return document.querySelector('.ProseMirror img')?.naturalWidth === 1")
    try await f.until("return document.querySelector('.mermaid-diagram svg') !== null")
    var style=ReadingStyle()
    style.family = .serif
    style.chinese="PingFang SC"
    f.show(try XCTUnwrap(f.editor.document?.id),style:style)
    try await f.until("return getComputedStyle(document.querySelector('.ProseMirror')).fontFamily.includes('Georgia') && [...document.fonts].some(f=>f.family.includes('Scratch Chinese Text')&&f.status==='loaded')")
  }

  func testContinuousTableSearchEditAndReopen() async throws {
    let rows = (0..<350).map { "| row\($0) | value\($0) |\n" }.joined()
    let original = "# Intro\n\n| Name | Value |\n| --- | --- |\n" + rows + "\nTail sentinel"
    let f = try await Fixture(original)
    defer { f.close() }
    let count = try await f.js("return document.querySelectorAll('.ProseMirror tr').length") as? Int
    XCTAssertEqual(count, 351)
    let singleSurface = try await f.js("""
      const table = editor.view.dom.querySelector('table');
      const scroll = table.closest('[data-editor-scroll]');
      return getComputedStyle(table).overflowY === 'visible' &&
        getComputedStyle(table.querySelector('td')).position === 'static' &&
        getComputedStyle(scroll, '::-webkit-scrollbar').width === '12px';
      """)
    XCTAssertEqual(singleSurface as? Bool, true)
    // Scrolling over a table must never flatten its entire DOM into a string.
    _ = try await f.js("""
      const scroll = document.querySelector('[data-editor-scroll]');
      const table = scroll.querySelector('table');
      const block = [...editor.view.dom.children].find(n => n.contains(table));
      window.anchorReads = 0;
      window.anchorBlock = block;
      Object.defineProperty(block, 'textContent', { configurable: true, get() {
        window.anchorReads++;
        return Object.getOwnPropertyDescriptor(Node.prototype, 'textContent').get.call(this);
      }});
      scroll.scrollTop += table.getBoundingClientRect().top - scroll.getBoundingClientRect().top + 10;
      scroll.dispatchEvent(new Event('scroll'));
      """)
    try await Task.sleep(for: .milliseconds(40))
    XCTAssertTrue(f.find.visibleParagraph.isEmpty)
    let value = await f.find.rich?.visibleAnchor()
    let anchor = try XCTUnwrap(value)
    XCTAssertTrue(anchor.contains("row0"), anchor)
    XCTAssertLessThanOrEqual(anchor.count, 80)
    let reads = try await f.js("return window.anchorReads")
    XCTAssertEqual(reads as? Int, 0)
    _ = try await f.js("return delete window.anchorBlock.textContent")
    _ = try await f.js("window.manuscriptCommand({action:'find',generation:window.referenceState().generation,text:'row349'})")
    try await f.until("return editor.state.doc.textBetween(editor.state.selection.from,editor.state.selection.to) === 'row349'")
    _ = try await f.js("editor.commands.insertContent('changed')")
    try await f.until("return window.referenceState().lastPublished.includes('changed')")
    try f.editor.save()
    let file = f.folder.appending(path:"clipboard.md")
    let saved = try String(contentsOf:file,encoding:.utf8)
    XCTAssertTrue(saved.contains("Tail sentinel"))
    for i in 0..<350 { XCTAssertTrue(saved.contains("value\(i)")) }
    let reopened = try await Fixture(saved)
    defer { reopened.close() }
    let result = try await reopened.js("return document.querySelectorAll('.ProseMirror tr').length")
    XCTAssertEqual(result as? Int, 351)
  }

  func testTallTableScrollReversalKeepsContentVisible() async throws {
    let token = String(repeating: "longpath", count: 18)
    let rows = (1...4100).map { "| \($0) | \(token)\($0) | item | active | file |\n" }.joined()
    let source = "| ID | Path | Kind | Status | Name |\n|---|---|---|---|---|\n" + rows
    let f = try await Fixture(source)
    defer { f.close() }
    let intact = try await f.js("""
      const t = editor.view.dom.querySelector('table'), s = t.closest('[data-editor-scroll]');
      const thumb = getComputedStyle(s, '::-webkit-scrollbar-thumb');
      return t.rows.length === 4101 && getComputedStyle(t).overflowY === 'visible' &&
        t.offsetWidth <= t.parentElement.clientWidth + 1 &&
        getComputedStyle(s, '::-webkit-scrollbar').width === '12px' &&
        thumb.borderLeftWidth === '4px' && thumb.minHeight === '32px' &&
        [...t.rows].slice(1).every((r,i) => r.cells.length === 5 &&
          r.cells[1].textContent === token + (i+1) &&
          r.cells[1].scrollWidth <= r.cells[1].clientWidth + 1 &&
          getComputedStyle(r.cells[1]).position === 'static');
      """, ["token": token])
    XCTAssertEqual(intact as? Bool, true)
    for index in [2050, 4098, 800, 4100] {
      let visible = try await f.js("""
        const t = editor.view.dom.querySelector('table'), s = t.closest('[data-editor-scroll]');
        const row = t.rows[index];
        row.scrollIntoView({block:'center',behavior:'instant'});
        const r = row.getBoundingClientRect(), v = s.getBoundingClientRect();
        return s.scrollTop > 0 && t.scrollTop === 0 && r.top < v.bottom && r.bottom > v.top;
        """, ["index": index])
      XCTAssertEqual(visible as? Bool, true, "row \(index)")
      // Sample the manuscript interior, excluding the toolbar and scrollbar.
      let config = WKSnapshotConfiguration()
      config.rect = f.web.bounds.insetBy(dx: 140, dy: 130)
      let image = try await f.web.takeSnapshot(configuration: config)
      let bitmap = try XCTUnwrap(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
      var ink = 0
      for y in stride(from: 0, to: bitmap.pixelsHigh, by: 4) {
        for x in stride(from: 0, to: bitmap.pixelsWide, by: 4) {
          if let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceGray),
             c.alphaComponent > 0.5 && c.whiteComponent < 0.65 { ink += 1 }
        }
      }
      XCTAssertGreaterThan(ink, 50, "blank manuscript near row \(index)")
    }
    XCTAssertFalse(f.editor.dirty)
    XCTAssertTrue(try Data(contentsOf: f.folder.appending(path: "clipboard.md")) == Data(source.utf8))
  }

  func testLargeTablePrivatePerformanceProbe() async throws {
    guard let path = ProcessInfo.processInfo.environment["SOUNDINK_TABLE_BENCH"] else { throw XCTSkip("Optional large-table copy benchmark") }
    let original = try Data(contentsOf: URL(fileURLWithPath: path))
    let start = Date()
    let f = try await Fixture(String(decoding: original, as: UTF8.self))
    defer { f.close() }
    let seconds = Date().timeIntervalSince(start)
    let fits = try await f.js("""
      const table = [...document.querySelectorAll('.ProseMirror table')].find(t => t.rows.length > 4000);
      return table && table.getBoundingClientRect().width <= table.parentElement.clientWidth + 1 &&
        [...table.querySelectorAll('td,th')].every(c => c.scrollWidth <= c.clientWidth + 1);
      """)
    XCTAssertEqual(fits as? Bool, true)
    print("TABLE_READY seconds=", f.readyTime)
    let metrics = try await f.js("return {rows:document.querySelectorAll('.ProseMirror tr').length,characters:editor.state.doc.textContent.length,last:document.querySelector(\".ProseMirror tr:last-child\")?.textContent.length}")
    let rows = try await f.js("return document.querySelectorAll('.ProseMirror tr').length") as? Int
    XCTAssertEqual(rows, 4459)
    let all = try await f.js("return window.referenceState().sourceText === window.referenceState().lastPublished")
    XCTAssertEqual(all as? Bool, true)
    print("TABLE_BENCH seconds=", seconds, "metrics=", String(describing: metrics))
    let cells = try await f.js("return document.querySelectorAll('.ProseMirror td,.ProseMirror th').length") as? Int
    XCTAssertGreaterThan(cells ?? 0, 22000)
    let data = try Data(contentsOf:f.folder.appending(path:"clipboard.md"))
    XCTAssertTrue(data == original)
    XCTAssertFalse(f.editor.dirty)
    XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath:path)), original)
  }

  func testPrivateAcceptanceDocumentUsesCopy() async throws {
    guard let path=ProcessInfo.processInfo.environment["SOUNDINK_TEST_REFERENCE_DOCUMENT"] else {throw XCTSkip("Optional private-copy acceptance")}
    let original=try Data(contentsOf:URL(fileURLWithPath:path))
    let f=try await Fixture(String(decoding:original,as:UTF8.self))
    defer {f.close()}
    XCTAssertFalse(f.editor.dirty)
    let structure=try await f.js("return {headings:document.querySelectorAll('.ProseMirror h1,.ProseMirror h2,.ProseMirror h3').length,lists:document.querySelectorAll('.ProseMirror ul,.ProseMirror ol').length}") as? [String:Int]
    XCTAssertGreaterThan(structure?["headings"] ?? 0,0)
    XCTAssertGreaterThan(structure?["lists"] ?? 0,0)
    _ = try await f.js("editor.commands.insertContentAt(editor.state.doc.content.size-1,' Acceptance marker')")
    for _ in 0..<100 {if f.editor.dirty||f.editor.representationError != nil {break};try await Task.sleep(for:.milliseconds(20))}
    XCTAssertNil(f.editor.representationError)
    try f.editor.save()
    XCTAssertTrue(try String(contentsOf:f.folder.appending(path:"clipboard.md"),encoding:.utf8).contains("Acceptance marker"))
    XCTAssertEqual(try Data(contentsOf:URL(fileURLWithPath:path)),original)
  }

  func testUnsafeExplicitDiscardReloadsSafeDocument() async throws {
    let f=try await Fixture("[`literal`](https://example.com/target)\n\nBody")
    defer {f.close()}
    _ = try await f.js("editor.storage.markdown.manager.serialize=()=>'Injected serialization failure'")
    _ = try await f.js("editor.commands.insertContentAt(editor.state.doc.content.size-1,' Unsafe')")
    for _ in 0..<100 {if f.editor.representationError != nil {break};try await Task.sleep(for:.milliseconds(20))}
    XCTAssertNotNil(f.editor.representationError)
    f.editor.cancel()
    try await f.until("return !editor.state.doc.textContent.includes('Unsafe') && window.referenceState().loading === false")
    XCTAssertNil(f.editor.representationError)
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
        let view = HybridEditor(resource: URL(fileURLWithPath: path).deletingLastPathComponent().appending(path: "reference/production.html"), editor: editor, find: find,
                                entry: entry.id, dark: false, reading: ReadingStyle(), liveWidth: 540,
                                leave: {}, back: {}, fallback: { XCTFail("native fallback") })
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 700, height: 540),
                              styleMask: .borderless, backing: .buffered, defer: false)
        let host = NSHostingView(rootView: view)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let web = try XCTUnwrap(locateReferenceWeb(host))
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

    private func locateReferenceWeb(_ view:NSView)->WKWebView? {
        if let web=view as? WKWebView{return web}
        return view.subviews.compactMap(locateReferenceWeb).first
    }

  func testOriginalLinkCommandAndNestedInputClipboard() async throws {
    let f=try await Fixture("[Alpha](https://example.com/path) Beta")
    defer {f.close()}
    try await f.select("Alpha")
    f.find.rich?.format(.link)
    try await f.until("return document.querySelector('.tippy-content input[type=url]') !== null")
    _ = try await f.js("const field=document.querySelector('.tippy-content input[type=url]');field.focus();field.select()")
    f.command("copy")
    try await f.waitForClipboard("https://example.com/path")
    f.setClipboard("https://example.org/new")
    f.command("paste")
    try await f.until("return document.querySelector('.tippy-content input[type=url]').value === 'https://example.org/new' && editor.state.doc.textContent === 'Alpha Beta'")
  }

  func testSelectionContextMenuKeepsGlossaryEntry() async throws {
    var term=""
    let f=try await Fixture("Alpha Beta",onTerm:{term=$0})
    defer {f.close()}
    try await f.select("Alpha")
    _ = try await f.js("editor.view.dom.querySelector('p').dispatchEvent(new MouseEvent('contextmenu',{bubbles:true,cancelable:true,clientX:690,clientY:490}))")
    try await f.until("return document.querySelectorAll('.soundink-context-menu [role=menuitem]').length === 4")
    let bounds=try await f.js("const box=document.querySelector('.soundink-context-menu').getBoundingClientRect();return box.right<=innerWidth && box.bottom<=innerHeight") as? Bool
    XCTAssertEqual(bounds,true)
    _ = try await f.js("document.querySelector('.soundink-context-menu button:last-child').click()")
    for _ in 0..<100 {if term == "Alpha" {break};try await Task.sleep(for:.milliseconds(20))}
    XCTAssertEqual(term,"Alpha")
  }

  func testReferencePrintIncludesLastParagraphAcrossPages() async throws {
    let text=(1...60).map{"Paragraph \($0): "+String(repeating:"Body content. ",count:8)}.joined(separator:"\n\n")
    let f=try await Fixture(text)
    defer {f.close()}
    let pdf=try await HybridEditor.Coordinator.printPDF(f.web,info:NSPrintInfo.shared)
    XCTAssertGreaterThan(pdf.pageCount,1)
    XCTAssertTrue(pdf.string?.contains("Paragraph 60:") == true)
    XCTAssertFalse(f.editor.dirty)
  }

  func testInlineCodeLinksSaveReopenAndUndoWithoutLoss() async throws {
    let source = """
    # Combinations

    Entities [`&nbsp; &#160;`](https://example.com/entities) and [`$& $1 $$`](https://example.com/replacement)

    [`literal`](https://example.com/a "Title") and [prefix `code` suffix](https://example.com/b).

    [**`bold`**](https://example.com/c) [*`italic`*](https://example.com/d) [~~`strike`~~](https://example.com/e)

    [``a`b``](https://example.com/f)[`next`](https://example.com/g) and [`` `edge` ``](https://example.com/h)

    | Name | Destination |
    | --- | --- |
    | [`table`](https://example.com/i) | [code `cell` label](https://example.com/j) |
    | [``a\\|b  c``](https://example.com/pipe) | [`same A`](https://example.com/same "First")[`same B`](https://example.com/same "Second") |

    $$
    x^2
    $$

    Body
    """
    let f=try await Fixture(source)
    defer {f.close()}
    let before=try await f.js("return editor.state.doc.toJSON()")
    let destinations=try await f.js("const targets=[];editor.state.doc.descendants(n=>n.marks.forEach(m=>{if(m.type.name==='link')targets.push(m.attrs.href)}));return [...new Set(targets)].sort()") as? [String]
    let codeLiterals=try await f.js("const values=[];editor.state.doc.descendants(n=>{if(n.isText&&n.marks.some(m=>m.type.name==='code'))values.push(n.text)});return values") as? [String]
    for literal in ["&nbsp; &#160;","$& $1 $$","a|b  c"] {XCTAssertTrue(codeLiterals?.contains(literal) == true)}
    XCTAssertEqual(destinations,["a","b","c","d","e","entities","f","g","h","i","j","pipe","replacement","same"].map{"https://example.com/"+$0})
    _ = try await f.js("editor.commands.insertContentAt(editor.state.doc.content.size-1,' updated')")
    for _ in 0..<100 {if f.editor.dirty||f.editor.representationError != nil {break};try await Task.sleep(for:.milliseconds(20))}
    XCTAssertNil(f.editor.representationError)
    XCTAssertTrue(f.editor.dirty)
    f.command("undo")
    try await f.until("return !editor.state.doc.textContent.endsWith(' updated')")
    XCTAssertNil(f.editor.representationError)
    f.command("redo")
    try await f.until("return editor.state.doc.textContent.endsWith(' updated')")
    for _ in 0..<100 {if f.editor.dirty {break};try await Task.sleep(for:.milliseconds(20))}
    XCTAssertNil(f.editor.representationError)
    try f.editor.save()
    let disk=try String(contentsOf:f.folder.appending(path:"clipboard.md"),encoding:.utf8)
    for suffix in ["a","b","c","d","e","f","g","h","i","j"] {XCTAssertTrue(disk.contains("https://example.com/"+suffix))}
    let entry=try Entry.openedMarkdown(f.folder.appending(path:"clipboard.md"))
    let other=f.folder.appending(path:"other.md")
    try "Other document".write(to:other,atomically:true,encoding:.utf8)
    let otherEntry=try Entry.openedMarkdown(other)
    try f.editor.open(otherEntry,root:f.folder);f.show(otherEntry.id)
    try await f.until("return editor.state.doc.textContent === 'Other document' && window.referenceState().loading === false")
    try f.editor.open(entry,root:f.folder);f.show(entry.id)
    try await f.until("return editor.state.doc.textContent.endsWith(' updated') && window.referenceState().loading === false")
    let after=try await f.js("return editor.state.doc.toJSON()")
    // Node-for-node comparison checks code marks, labels, links and link titles,
    // while allowing the reference serializer's empty trailing paragraph.
    let same=try await f.js("""
      const canonical=n=>{
        const out={...n};
        if(out.content)out.content=out.content.map(canonical).filter(n=>!(n.type==='paragraph'&&!n.content?.length));
        if(out.type==='text')out.text=out.text.replace(/ updated$/,'');
        return Object.fromEntries(Object.keys(out).sort().map(k=>[k,out[k]]));
      };
      const stable=value=>Array.isArray(value)?value.map(stable):value&&typeof value==='object'?Object.fromEntries(Object.keys(value).sort().map(k=>[k,stable(value[k])])):value;
      return JSON.stringify(stable(canonical(before)))===JSON.stringify(stable(canonical(after)));
      """,["before":try XCTUnwrap(before),"after":try XCTUnwrap(after)]) as? Bool
    if same != true {
      let data=try JSONSerialization.data(withJSONObject:["before":try XCTUnwrap(before),"after":try XCTUnwrap(after)],options:[.prettyPrinted,.sortedKeys])
      try data.write(to:URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appending(path:".build/code-links-roundtrip.json"))
    }
    XCTAssertEqual(same,true)
  }

  func testEditingLinkedCodeLabelKeepsCodeAndDestination() async throws {
    let f=try await Fixture("[`oldLabel`](https://example.com/target)")
    defer {f.close()}
    try await f.select("oldLabel")
    f.setClipboard("newLabel");f.command("paste")
    try await f.until("return editor.state.doc.textContent.includes('newLabel')")
    for _ in 0..<100 {if f.editor.dirty||f.editor.representationError != nil {break};try await Task.sleep(for:.milliseconds(20))}
    XCTAssertNil(f.editor.representationError)
    let preserved=try await f.js("const nodes=[];editor.state.doc.descendants(n=>{if(n.isText&&n.text.includes('newLabel'))nodes.push(n)});return nodes.some(n=>n.marks.some(m=>m.type.name==='code')&&n.marks.some(m=>m.type.name==='link'&&m.attrs.href==='https://example.com/target'))") as? Bool
    XCTAssertEqual(preserved,true)
    f.command("undo")
    try await f.until("return editor.state.doc.textContent === 'oldLabel'")
    f.command("redo")
    try await f.until("return editor.state.doc.textContent === 'newLabel'")
    try f.editor.save()
    let disk=try String(contentsOf:f.folder.appending(path:"clipboard.md"),encoding:.utf8)
    XCTAssertTrue(disk.contains("`newLabel`"));XCTAssertTrue(disk.contains("https://example.com/target"))
  }
}
