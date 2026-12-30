import SwiftUI
import WebKit
import XCTest

@testable import SoundCanvas

@MainActor
final class ClipboardTests: XCTestCase {
  @MainActor private final class Fixture {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let editor = JournalEditor()
    let find = PageSearch()
    let window: NSWindow
    let host: NSHostingView<HybridEditor>
    let web: WKWebView
    private let savedClipboard: [[(NSPasteboard.PasteboardType, Data)]]

    init(_ source: String = "Alpha Beta") async throws {
      let resource = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_TEST_SIDEBAR"])
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let file = folder.appending(path: "clipboard.md")
      try source.write(to: file, atomically: true, encoding: .utf8)
      let entry = try Entry.openedMarkdown(file)
      try editor.open(entry, root: folder)
      window = NSWindow(
        contentRect: .init(x: 0, y: 0, width: 700, height: 500),
        styleMask: .borderless, backing: .buffered, defer: false)
      host = NSHostingView(
        rootView: HybridEditor(
          resource: URL(fileURLWithPath: resource).deletingLastPathComponent().appending(
            path: "Manuscript.html"),
          editor: editor, find: find, entry: entry.id, dark: false, reading: ReadingStyle(),
          liveWidth: nil,
          leave: {}, back: {}, fallback: { XCTFail("Unexpected native fallback") }))
      window.contentView = host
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
        "return !!document.querySelector('.ProseMirror')?.editor && document.querySelector('.ProseMirror').textContent.length > 0"
      )
      _ = try await js("editor.commands.focus()")
      window.makeFirstResponder(web)
      try await Task.sleep(for: .milliseconds(40))
    }

    func close() {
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

    func hover(_ selector: String = "td a") async throws {
      _ = try await js("const a=document.querySelector(selector);a.dispatchEvent(new PointerEvent('pointerover',{bubbles:true}));", ["selector":selector])
      try await until("return document.querySelector('.link-preview')?.hidden === false")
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

  func testScratchTypographyReferenceMetricsAndTracking() async throws {
    // Independently measured from Scratch 9a0cf13 + Typography 0.5.19,
    // at 15px / 1.6, not values derived from the implementation under test.
    let f = try await Fixture("# Heading\n\nBody text.\n\n- One\n  - Two\n    - Three\n\n8. Eight\n9. Nine\n\n> Quote\n\n```swift\nlet x = 1\n```\n\n| A | B |\n| --- | --- |\n| North | South |")
    defer { f.close() }
    try await f.until("return document.querySelectorAll('ul').length===3 && !!document.querySelector('.code-block pre')")
    let metrics: [(String, String, Double)] = [
      (".prose", "fontSize", 15), (".prose", "lineHeight", 24),
      (".prose", "paddingTop", 32), (".prose", "paddingBottom", 96),
      ("h1", "fontSize", 33.75), (".prose > p", "marginBottom", 13.125),
      ("ul", "paddingInlineStart", 18.75), ("ul ul", "paddingInlineStart", 18.75),
      ("ul ul ul", "paddingInlineStart", 18.75), ("ol", "paddingInlineStart", 18.75),
      ("blockquote", "marginTop", 25), ("blockquote", "marginBottom", 25),
      ("blockquote", "borderLeftWidth", 4), ("blockquote", "fontWeight", 500),
      (".code-block pre", "fontSize", 13.3333), (".code-block pre", "paddingTop", 32),
      (".code-block pre", "paddingBottom", 12), ("th", "paddingLeft", 11.25),
    ]
    for (selector, property, expected) in metrics {
      let value = try await f.js("return parseFloat(getComputedStyle(document.querySelector(selector))[property])", ["selector":selector,"property":property]) as? Double
      XCTAssertEqual(try XCTUnwrap(value), expected, accuracy: 0.03, selector + " " + property)
    }
    let semantics = try await f.js("""
      return getComputedStyle(document.querySelector('blockquote')).fontStyle==='italic' &&
        getComputedStyle(document.querySelector('blockquote p'),'::before').content!=='none' &&
        getComputedStyle(document.querySelector('ul ul')).listStyleType==='disc' &&
        getComputedStyle(document.querySelector('ol')).listStyleType==='decimal' &&
        document.querySelector('ol').start===8 && document.querySelector('table').classList.contains('not-prose');
      """)
    XCTAssertEqual(semantics as? Bool, true)
    _ = try await f.js("document.getElementById('root').style.letterSpacing='1.5px'")
    let tracking = try await f.js("return getComputedStyle(document.querySelector('.prose > p')).letterSpacing") as? String
    XCTAssertEqual(tracking, "1.5px")
    _ = try await f.js("document.documentElement.classList.add('dark');document.querySelector('.ProseMirror').dir='rtl'")
    let modes = try await f.js("return getComputedStyle(document.querySelector('ul')).paddingInlineStart==='18.75px' && getComputedStyle(document.querySelector('blockquote')).fontStyle==='italic'")
    XCTAssertEqual(modes as? Bool, true)
    XCTAssertFalse(f.editor.dirty)
  }

  func testLocalTableDocumentAcceptance() async throws {
    guard let path = ProcessInfo.processInfo.environment["SOUNDINK_TEST_TABLE_DOCUMENT"] else {
      throw XCTSkip("Optional local document acceptance; private content is never a committed fixture")
    }
    let source = try String(contentsOfFile: path, encoding: .utf8)
    let f = try await Fixture(source)
    defer { f.close() }
    try await f.until("return document.querySelectorAll('table tr').length === 7")
    print("TABLE_ACCEPTANCE", try await f.js("""
      const table = document.querySelector('table');
      const r = table.getBoundingClientRect();
      return JSON.stringify({rows:table.rows.length,cells:table.querySelectorAll('td,th').length,
        table:[r.x,r.width],client:table.clientWidth,scroll:table.scrollWidth,
        viewport:innerWidth,types:editor.state.doc.content.content.map(n=>n.type.name)});
      """) ?? "none")
    if let snapshot = ProcessInfo.processInfo.environment["SOUNDINK_TEST_TABLE_SNAPSHOT"] {
      let image = try await f.web.takeSnapshot(configuration: nil)
      if let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data) {
        try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: snapshot))
      }
    }
    XCTAssertEqual(f.editor.displayedText, source)
    let title = try await f.js("return editor.state.doc.firstChild.textContent") as? String
    let heading = try XCTUnwrap(title)
    try await f.select(heading)
    _ = try await f.js("editor.commands.insertContent('Acceptance copy')")
    let updated = source.replacingOccurrences(of: heading, with: "Acceptance copy")
    try await f.draft(updated)
    try f.editor.save()
    let saved = try String(contentsOf: f.folder.appending(path: "clipboard.md"), encoding: .utf8)
    XCTAssertEqual(saved, updated)
    let reopened = try await Fixture(saved)
    defer { reopened.close() }
    try await reopened.until("return document.querySelectorAll('table tr').length === 7 && document.querySelectorAll('td,th').length === 14")
  }

  func testTableWhitespaceKeepsStructuredEditingAndExactSource() async throws {
    let table = "| A | B |\n| --- | --- |\n| North | South |"
    for suffix in ["\n\n\n ", "\n \n\t\n", "\n  \n\n## Next\n\n    let x = 1  \n\n"] {
      let source = "# Title\n\nBefore\n\n" + table + suffix
      let f = try await Fixture(source)
      try await f.until("return document.querySelectorAll('table tr').length === 2")
      XCTAssertEqual(f.editor.displayedText, source)
      try await f.select("Before")
      _ = try await f.js("editor.commands.insertContent('After')")
      try await f.draft(source.replacingOccurrences(of: "Before", with: "After"))
      f.command("undo")
      try await f.draft(source)
      f.close()
    }
    let crlf = ("# Title\n\n" + table + "\n\n ").replacingOccurrences(of: "\n", with: "\r\n")
    let f = try await Fixture(crlf)
    defer { f.close() }
    try await f.until("return document.querySelectorAll('table tr').length === 2")
    try await f.select("North")
    _ = try await f.js("editor.commands.insertContent('Polar')")
    try await f.draft(crlf.replacingOccurrences(of: "North", with: "Polar"))
    f.command("undo")
    try await f.draft(crlf)
  }

  func testLinkHoverActionsTargetTableLinkAndPreserveMarks() async throws {
    let href = "https://example.org/a-long-link/" + String(repeating: "section/", count: 24)
    let source = "Before [Other](https://other.example)\n\n| A | B |\n| --- | --- |\n| [**North** `Star`](" + href + ") | South |\n\n "
    let f = try await Fixture(source)
    defer { f.close() }
    try await f.select("Before")
    let selection = try await f.js("return JSON.stringify(editor.state.selection.toJSON())") as? String
    for width in [360.0,700.0] {
      f.host.setFrameSize(.init(width: width, height: 500))
      f.host.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .milliseconds(80))
      try await f.hover()
      let fits = try await f.js("""
        const bar=document.querySelector('.link-preview'),r=bar.getBoundingClientRect();
        const buttons=[...bar.querySelectorAll('button')].map(b=>b.getBoundingClientRect());
        return r.left>=0 && r.right<=innerWidth && buttons.length===3 &&
          buttons.every(b=>b.top===buttons[0].top && b.left>=r.left && b.right<=r.right) &&
          getComputedStyle(document.querySelector('td a')).textDecorationLine==='underline' &&
          getComputedStyle(document.querySelector('td a')).color==='rgb(23, 92, 211)';
        """)
      XCTAssertEqual(fits as? Bool, true)
      let after = try await f.js("return JSON.stringify(editor.state.selection.toJSON())") as? String
      XCTAssertEqual(after, selection)
      _ = try await f.js("""
        const bar=document.querySelector('.link-preview');
        document.querySelector('td a').dispatchEvent(new PointerEvent('pointerout',{bubbles:true,relatedTarget:bar}));
        bar.dispatchEvent(new PointerEvent('pointerenter'));
        """)
      try await Task.sleep(for: .milliseconds(220))
      try await f.until("return !document.querySelector('.link-preview').hidden")
    }
    f.setClipboard("OLD")
    _ = try await f.js("document.querySelector('[data-link-action=copy]').click()")
    try await f.waitForClipboard(href)
    _ = try await f.js("document.querySelector('[data-link-action=edit]').click()")
    try await f.until("return document.querySelector('.note-popup input')?.value === href", ["href":href])
    _ = try await f.js("""
      const input=document.querySelector('.note-popup input');input.value='docs/';
      input.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));
      """)
    try await f.draft(source.replacingOccurrences(of: href, with: "docs/"))
    try await f.until("return document.querySelector('td a[href=\"docs/\"] strong')?.textContent === 'North' && document.querySelector('td a code')?.textContent === 'Star'")
    try await f.hover()
    _ = try await f.js("document.querySelector('[data-link-action=remove]').click()")
    try await f.until("return !document.querySelector('td a') && !!document.querySelector('td strong') && !!document.querySelector('td code') && !!document.querySelector('a[href=\"https://other.example\"]')")
    f.command("undo")
    try await f.draft(source.replacingOccurrences(of: href, with: "docs/"))
    f.command("undo")
    try await f.draft(source)
  }

  func testLinkPreviewDismissesStaleTargetsAndRejectsScriptEdits() async throws {
    let f = try await Fixture("[Alpha](https://example.org) Beta")
    defer { f.close() }
    try await f.hover("p a")
    _ = try await f.js("document.querySelector('[data-link-action=edit]').click()")
    _ = try await f.js("""
      const input=document.querySelector('.note-popup input');input.value='javascript:alert(1)';
      document.querySelector('.note-popup:not(.link-preview) button').click();
      """)
    try await f.until("return document.querySelector('.note-popup input')?.getAttribute('aria-invalid') === 'true' && document.querySelector('a').getAttribute('href')==='https://example.org'")
    _ = try await f.js("document.querySelector('.note-popup input').dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}))")
    try await f.hover("p a")
    try await f.select("Beta")
    _ = try await f.js("editor.commands.insertContent('Changed');document.querySelector('[data-link-action=remove]').click()")
    try await f.until("return document.querySelector('.link-preview').hidden && document.querySelector('a')?.textContent === 'Alpha'")
    _ = try await f.js("document.getElementById('root').lang='en';document.documentElement.classList.add('dark')")
    try await f.hover("p a")
    try await f.until("return document.querySelector('[data-link-action=copy]').getAttribute('aria-label')==='Copy link' && getComputedStyle(document.querySelector('a')).color==='rgb(139, 184, 255)'")
    _ = try await f.js("document.dispatchEvent(new Event('scroll'))")
    try await f.until("return document.querySelector('.link-preview').hidden")
  }

  func testAdjacentLinksWithSameURLKeepSeparateTitleRanges() async throws {
    let f = try await Fixture("[One](https://example.org \"First\")[Two](https://example.org \"Second\")")
    defer { f.close() }
    try await f.hover("a[title=Second]")
    _ = try await f.js("document.querySelector('[data-link-action=remove]').click()")
    try await f.until("return document.querySelectorAll('a').length===1 && document.querySelector('a').getAttribute('title')==='First' && editor.state.doc.textContent==='OneTwo'")
    f.command("undo")
    try await f.until("return document.querySelectorAll('a').length===2")
  }

  func testLinkInputClipboardPreservesBodyAndSupportsUndo() async throws {
    let f = try await Fixture()
    defer { f.close() }
    try await f.select("Alpha")
    f.find.rich?.format(.link)
    try await f.until("return !!document.querySelector('.note-popup input')")
    _ = try await f.js(
      "const input = document.querySelector('.note-popup input'); input.value = 'https://example.org'; input.focus(); input.select()"
    )
    f.setClipboard("OLD")
    f.command("copy")
    try await f.waitForClipboard("https://example.org")
    f.command("cut")
    try await f.until(
      "return document.querySelector('.note-popup input')?.value === '' && editor.state.doc.textContent === 'Alpha Beta'"
    )
    f.command("undo")
    try await f.until(
      "return document.querySelector('.note-popup input')?.value === 'https://example.org'")
    f.command("redo")
    try await f.until("return document.querySelector('.note-popup input')?.value === ''")
    f.command("undo")
    try await f.until(
      "return document.querySelector('.note-popup input')?.value === 'https://example.org'")
    _ = try await f.js("document.querySelector('.note-popup input').select()")
    f.setClipboard("https://new.example")
    f.command("paste")
    try await f.until(
      "return document.querySelector('.note-popup input')?.value === 'https://new.example' && editor.state.doc.textContent === 'Alpha Beta'"
    )
    f.command("undo")
    try await f.until(
      "return document.querySelector('.note-popup input')?.value === 'https://example.org'")
  }

  func testTextareaClipboardUsesItsOwnSelection() async throws {
    let f = try await Fixture()
    defer { f.close() }
    try await f.select("Alpha")
    _ = try await f.js(
      "const field = document.createElement('textarea'); field.id = 'formula-fixture'; field.value = 'x^2 + y'; document.body.append(field); field.focus(); field.setSelectionRange(0,3)"
    )
    f.command("copy")
    try await f.waitForClipboard("x^2")
    f.command("cut")
    try await f.until(
      "return document.getElementById('formula-fixture').value === ' + y' && editor.state.doc.textContent === 'Alpha Beta'"
    )
    f.setClipboard("z^2")
    f.command("paste")
    try await f.until(
      "return document.getElementById('formula-fixture').value === 'z^2 + y' && editor.state.doc.textContent === 'Alpha Beta'"
    )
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

  func testMergedTableClipboardPreservesSpannedColumns() async throws {
    let f = try await Fixture()
    defer { f.close() }
    _ = try await f.js(
      """
      const cell = (text, colspan=1) => ({type:'tableCell',attrs:{colspan},content:[{type:'paragraph',content:[{type:'text',text}]}]});
      editor.commands.setContent({type:'doc',content:[{type:'table',content:[
          {type:'tableRow',content:[cell('Merged',2)]},
          {type:'tableRow',content:[cell('Gamma'),cell('Delta')]}
      ]}]});
      const cells=[];
      editor.state.doc.descendants((node,pos)=>{if(node.type.name==='tableCell')cells.push(pos)});
      editor.commands.setCellSelection({anchorCell:cells[0],headCell:cells[2]});
      """)
    f.command("copy")
    try await f.waitForClipboard("Merged\t\nGamma\tDelta")
    XCTAssertTrue(NSPasteboard.general.string(forType: .html)?.contains("colspan=\"2\"") == true)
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
}
