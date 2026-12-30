import SwiftUI
import WebKit
import XCTest

@testable import SoundCanvas

@MainActor
final class InteractionAuditTests: XCTestCase {
  func testManuscriptInteractionInventory() async throws {
    _ = NSApplication.shared
    let resource = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDCANVAS_TEST_SIDEBAR"])
    let output = try XCTUnwrap(ProcessInfo.processInfo.environment["SOUNDINK_AUDIT_OUTPUT"])
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: "audit.md")
    try "# Audit\n\nFixture".write(to: file, atomically: true, encoding: .utf8)
    let entry = try Entry.openedMarkdown(file)
    let editor = JournalEditor()
    let find = PageSearch()
    try editor.open(entry, root: folder)
    let view = HybridEditor(
      resource: URL(fileURLWithPath: resource).deletingLastPathComponent().appending(
        path: "Manuscript.html"),
      editor: editor, find: find, entry: entry.id, dark: false, reading: ReadingStyle(),
      liveWidth: nil,
      leave: {}, back: {}, fallback: { XCTFail("Unexpected fallback") })
    let window = NSWindow(
      contentRect: .init(x: 0, y: 0, width: 700, height: 540), styleMask: .titled,
      backing: .buffered, defer: false)
    let host = NSHostingView(rootView: view)
    let container = NSView(frame: window.contentLayoutRect)
    host.frame = container.bounds
    container.addSubview(host)
    window.contentView = container
    defer { window.contentView = nil }
    host.layoutSubtreeIfNeeded()
    func webView(_ view: NSView) -> WKWebView? {
      if let web = view as? WKWebView { return web }
      return view.subviews.compactMap(webView).first
    }
    let web = try XCTUnwrap(webView(host))
    for _ in 0..<120 {
      if try await web.evaluateJavaScript("!!document.querySelector('.ProseMirror')?.editor")
        as? Bool == true
      {
        break
      }
      try await Task.sleep(for: .milliseconds(25))
    }
    let board = NSPasteboard.general
    let previous =
      board.pasteboardItems?.map { item in
        item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
      } ?? []
    defer {
      board.clearContents()
      board.writeObjects(
        previous.map { values in
          let item = NSPasteboardItem()
          for (type, data) in values { item.setData(data, forType: type) }
          return item
        })
    }
    var rows = [[String: Any]]()
    func record(_ id: String, _ expected: String, _ actual: String) {
      rows.append(["id": id, "expected": expected, "actual": actual, "pass": expected == actual])
      if let data = try? JSONSerialization.data(
        withJSONObject: rows, options: [.prettyPrinted, .sortedKeys])
      {
        try? data.write(to: URL(fileURLWithPath: output), options: .atomic)
      }
    }
    func js(_ script: String) async throws -> Any? { try await web.evaluateJavaScript(script) }
    func text() async throws -> String {
      try await js("auditEditor.state.doc.textContent") as? String ?? ""
    }
    func reset(_ nodes: [[String: Any]]) async throws {
      let data = try JSONSerialization.data(withJSONObject: ["type": "doc", "content": nodes])
      let json = String(decoding: data, as: UTF8.self)
      _ = try await js(
        "window.auditEditor=document.querySelector('.ProseMirror').editor; auditEditor.commands.setContent(\(json)); auditEditor.commands.focus();"
      )
      window.makeFirstResponder(web)
      try await Task.sleep(for: .milliseconds(80))
    }
    func select(_ needle: String) async throws {
      let value = String(
        decoding: try JSONSerialization.data(withJSONObject: [needle]), as: UTF8.self)
      _ = try await js(
        """
        (() => { const needle=\(value)[0]; let found=false;
          auditEditor.state.doc.descendants((node,pos)=>{
            if (!found && node.isText && node.text.includes(needle)) {
              const from=pos+node.text.indexOf(needle);
              auditEditor.commands.setTextSelection({from,to:from+needle.length});found=true;
            }
          }); if (!found) throw Error('Selection missing');
        })()
        """)
    }
    func command(_ action: String) async throws {
      XCTAssertTrue(find.rich?.performEditingCommand(action) == true)
      try await Task.sleep(for: .milliseconds(150))
    }
    func paragraph(_ text: String) -> [String: Any] {
      ["type": "paragraph", "content": [["type": "text", "text": text]]]
    }
    func code(_ text: String) -> [String: Any] {
      [
        "type": "codeBlock", "attrs": ["language": "swift"],
        "content": [["type": "text", "text": text]],
      ]
    }
    func cell(_ text: String) -> [String: Any] {
      ["type": "tableCell", "content": [paragraph(text)]]
    }
    let table: [String: Any] = [
      "type": "table",
      "content": [
        ["type": "tableRow", "content": [cell("北极星"), cell("Beta")]],
        ["type": "tableRow", "content": [cell("Gamma"), cell("Delta")]],
      ],
    ]
    let samples: [(String, [[String: Any]], String)] = [
      ("plain", [paragraph("Alpha 海🌊 Beta")], "海🌊"),
      (
        "bold",
        [
          [
            "type": "paragraph",
            "content": [["type": "text", "text": "Alpha", "marks": [["type": "bold"]]]],
          ]
        ], "Alpha"
      ),
      (
        "inline-code",
        [
          [
            "type": "paragraph",
            "content": [["type": "text", "text": "x < y", "marks": [["type": "code"]]]],
          ]
        ], "x < y"
      ),
      ("code-substring", [code("let alpha = 1\nlet beta = 2")], "alpha"),
      ("code-multiline", [code("let alpha = 1\n\tlet beta = 2")], "let alpha = 1\n\tlet beta = 2"),
      ("table-text", [table], "北极星"),
    ]
    for (id, nodes, needle) in samples {
      try await reset(nodes)
      let original = try await text()
      try await select(needle)
      board.clearContents()
      try await command("copy")
      record(id + ".copy-text", needle, board.string(forType: .string) ?? "<nil>")
      record(id + ".copy-preserves-doc", original, try await text())
      try await command("cut")
      record(
        id + ".cut-removes-only-selection", original.replacingOccurrences(of: needle, with: ""),
        try await text())
      _ = try await js("auditEditor.commands.undo()")
      record(id + ".cut-undo", original, try await text())
      _ = try await js("auditEditor.commands.redo()")
      record(
        id + ".cut-redo", original.replacingOccurrences(of: needle, with: ""), try await text())
    }
    for (id, nodes, needle) in [
      ("code-plain", [code("Alpha Beta")], "Alpha"), ("table-plain", [table], "北极星"),
      ("paragraph-plain", [paragraph("Alpha Beta")], "Alpha"),
    ] {
      try await reset(nodes)
      let original = try await text()
      try await select(needle)
      board.clearContents()
      board.setString("Pasted 🌊\nsecond", forType: .string)
      try await command("paste")
      record(
        id + ".paste",
        original.replacingOccurrences(
          of: needle, with: id == "code-plain" ? "Pasted 🌊\nsecond" : "Pasted 🌊second"),
        try await text())
      _ = try await js("auditEditor.commands.undo()")
      record(id + ".paste-undo", original, try await text())
    }
    try await reset([code("Alpha Beta")])
    try await select("Alpha")
    board.clearContents()
    board.setString("RAW", forType: .string)
    board.setString("<b>HTML</b>", forType: .html)
    try await command("paste")
    record("code-html.paste-prefers-plain", "RAW Beta", try await text())
    try await reset([code("let alpha = 1\n\tlet beta = 2")])
    board.clearContents()
    _ = try await js("document.querySelector('.code-copy, .code-options > button:last-child').click()")
    try await Task.sleep(for: .milliseconds(150))
    record(
      "code-button.copy-text", "let alpha = 1\n\tlet beta = 2",
      board.string(forType: .string) ?? "<nil>")
    for delay in [0, 20, 150] {
      try await reset([paragraph("Alpha Beta")])
      try await select("Alpha")
      board.clearContents()
      board.setString("STALE", forType: .string)
      XCTAssertTrue(find.rich?.performEditingCommand("cut") == true)
      if delay > 0 { try await Task.sleep(for: .milliseconds(delay)) }
      XCTAssertTrue(find.rich?.performEditingCommand("paste") == true)
      try await Task.sleep(for: .milliseconds(200))
      record("rapid-cut-paste-\(delay)ms", "Alpha Beta", try await text())
    }
    try await reset([table])
    _ = try await js(
      """
      window.auditCells=[];auditEditor.state.doc.descendants((n,p)=>{if(n.type.name==='tableCell')auditCells.push(p)});
      auditEditor.commands.setCellSelection({anchorCell:auditCells[0],headCell:auditCells[3]});
      """)
    board.clearContents()
    try await command("copy")
    record(
      "table-rectangle.copy-tsv", "北极星\tBeta\nGamma\tDelta",
      board.string(forType: .string) ?? "<nil>")
    record(
      "table-rectangle.has-html", "true",
      String(board.string(forType: .html)?.contains("<table") == true))
    for (id, anchor, head, expected) in [
      ("row", 0, 1, "北极星\tBeta"), ("column", 0, 2, "北极星\nGamma"),
      ("whole", 0, 3, "北极星\tBeta\nGamma\tDelta"), ("reverse", 3, 0, "北极星\tBeta\nGamma\tDelta"),
    ] {
      try await reset([table])
      _ = try await js(
        "window.auditCells=[];auditEditor.state.doc.descendants((n,p)=>{if(n.type.name==='tableCell')auditCells.push(p)});auditEditor.commands.setCellSelection({anchorCell:auditCells[\(anchor)],headCell:auditCells[\(head)]})"
      )
      board.clearContents()
      try await command("copy")
      record("table-" + id + ".copy-tsv", expected, board.string(forType: .string) ?? "<nil>")
    }
    let header: [String: Any] = [
      "type": "tableRow",
      "content": [
        ["type": "tableHeader", "content": [paragraph("A")]],
        ["type": "tableHeader", "content": [paragraph("B")]],
      ],
    ]
    var headedTable = table
    headedTable["content"] = [header] + (table["content"] as! [[String: Any]])
    try await reset([headedTable])
    _ = try await js(
      """
      window.auditCells=[];
      auditEditor.state.doc.descendants((n,p)=>{if(['tableCell','tableHeader'].includes(n.type.name))auditCells.push(p)});
      auditEditor.commands.setCellSelection({anchorCell:auditCells[0],headCell:auditCells.at(-1)});
      """)
    board.clearContents()
    try await command("copy")
    record(
      "table-headed-whole.copy-tsv", "A\tB\n北极星\tBeta\nGamma\tDelta",
      board.string(forType: .string) ?? "<nil>")
    try await reset([code("Alpha Beta")])
    try await select("Alpha")
    board.clearContents()
    board.setString("`literal` **bold**\n\tindent", forType: .string)
    try await command("paste")
    record("code-paste.markup-stays-literal", "`literal` **bold**\n\tindent Beta", try await text())
    try await reset([code("Alpha Beta")])
    try await select("Alpha")
    try await command("copy")
    try await select("Beta")
    try await command("paste")
    record("code-copy-paste.roundtrip", "Alpha Alpha", try await text())
    for action in ["copy", "cut", "paste"] {
      try await reset([paragraph("Alpha Beta")])
      try await select("Alpha")
      find.rich?.format(.link)
      try await Task.sleep(for: .milliseconds(150))
      _ = try await js(
        "(()=>{const input=document.querySelector('.note-popup input');input.value='https://example.org';input.focus();input.setSelectionRange(0,input.value.length)})()"
      )
      window.makeFirstResponder(web)
      board.clearContents()
      board.setString("https://new.example", forType: .string)
      try await command(action)
      if action == "copy" {
        record("link-input.copy", "https://example.org", board.string(forType: .string) ?? "<nil>")
      }
      let fieldValue =
        try await js("document.querySelector('.note-popup input')?.value ?? '<missing>'") as? String
        ?? "<nil>"
      record(
        "link-input." + action + "-field",
        action == "cut" ? "" : action == "paste" ? "https://new.example" : "https://example.org",
        fieldValue)
      record("link-input." + action + "-preserves-body", "Alpha Beta", try await text())
      _ = try await js(
        "document.querySelector('.note-popup input')?.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}))"
      )
    }
    let field = ManuscriptTextView(frame: .init(x: 0, y: 0, width: 200, height: 40))
    container.addSubview(field)
    field.string = "Native 🌊 source"
    field.isEditable = true
    field.allowsUndo = true
    field.setSelectedRange(NSRange(location: 7, length: 2))
    window.makeFirstResponder(field)
    record(
      "focus.native-field-not-intercepted", "false", String(find.rich?.performEditingCommand("copy") == true))
    board.clearContents()
    field.copy(nil)
    record("native-source.copy-emoji", "🌊", board.string(forType: .string) ?? "<nil>")
    field.cut(nil)
    record("native-source.cut", "Native  source", field.string)
    field.undoManager?.undo()
    record("native-source.undo", "Native 🌊 source", field.string)
    field.setSelectedRange(NSRange(location: 0, length: 6))
    board.clearContents()
    board.setString("Replaced", forType: .string)
    field.paste(nil)
    record("native-source.paste", "Replaced 🌊 source", field.string)
    window.makeFirstResponder(web)
    try await reset([paragraph("Alpha Beta")])
    _ = try await js("auditEditor.commands.setTextSelection(1)")
    board.clearContents()
    board.setString("UNCHANGED", forType: .string)
    try await command("copy")
    record("collapsed-selection.copy-noop", "UNCHANGED", board.string(forType: .string) ?? "<nil>")
    try await reset([paragraph("Alpha Beta")])
    try await select("Alpha")
    _ = try await js(
      "document.querySelector('.ProseMirror').dispatchEvent(new CompositionEvent('compositionstart',{bubbles:true}))"
    )
    try await Task.sleep(for: .milliseconds(60))
    record(
      "ime-composition.clipboard-not-intercepted", "false",
      String(find.rich?.performEditingCommand("cut") == true))
    _ = try await js(
      "document.querySelector('.ProseMirror').dispatchEvent(new CompositionEvent('compositionend',{bubbles:true}))"
    )
    try await Task.sleep(for: .milliseconds(60))
    try await reset([paragraph("Alpha Beta")])
    try await select("Alpha")
    window.makeKeyAndOrderFront(nil)
    record("context-menu.window-key", "true", String(window.isKeyWindow))
    let rightClick =
      try await js(
        """
        (()=>{const word=document.querySelector('.ProseMirror p');const r=word.getBoundingClientRect();
        word.dispatchEvent(new MouseEvent('contextmenu',{bubbles:true,cancelable:true,clientX:r.left+4,clientY:r.top+4}));
        return [...document.querySelectorAll('.text-menu [data-command]')].map(n=>n.dataset.command).join(',')})()
        """) as? String ?? ""
    record(
      "context-menu.includes-clipboard", "true",
      String(["cut", "copy", "paste"].allSatisfy { rightClick.contains($0) }))
    board.clearContents()
    _ = try await js("document.querySelector('.text-menu [data-command=copy]')?.click()")
    try await Task.sleep(for: .milliseconds(150))
    record("context-menu.copy", "Alpha", board.string(forType: .string) ?? "<nil>")
    window.orderOut(nil)
    // Restore all system clipboard representations after the probe.
    let data = try JSONSerialization.data(
      withJSONObject: rows, options: [.prettyPrinted, .sortedKeys])
    try data.write(to: URL(fileURLWithPath: output))
    print(
      "INTERACTION_AUDIT checks=\(rows.count) mismatches=\(rows.filter { $0["pass"] as? Bool == false }.count)"
    )
  }
}
