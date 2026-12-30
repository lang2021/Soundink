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

    func until(_ script: String) async throws {
      for _ in 0..<100 {
        if try await js(script) as? Bool == true { return }
        try await Task.sleep(for: .milliseconds(20))
      }
      XCTFail("Timed out waiting for " + script)
      throw Failure("Clipboard condition timed out")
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
