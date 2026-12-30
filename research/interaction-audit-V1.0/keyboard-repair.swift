import ApplicationServices
import Cocoa

let pid = pid_t(CommandLine.arguments[1])!
let app = AXUIElementCreateApplication(pid)
var rows = [[String: Any]]()
func attribute(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
  var value: CFTypeRef?
  AXUIElementCopyAttributeValue(el, name as CFString, &value)
  return value
}
func area(_ el: AXUIElement) -> AXUIElement? {
  if attribute(el, kAXRoleAttribute) as? String == kAXTextAreaRole { return el }
  for child in attribute(el, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
    if let found = area(child) { return found }
  }
  return nil
}
func wait(_ seconds: Double = 0.2) {
  RunLoop.current.run(until: Date().addingTimeInterval(seconds))
}
func key(_ code: CGKeyCode, _ shift: Bool = false) {
  for down in [true, false] {
    let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
    event.flags = shift ? [.maskCommand, .maskShift] : [.maskCommand]
    event.postToPid(pid)
  }
  wait()
}
func record(_ id: String, _ expected: String, _ actual: String) {
  rows.append(["id": id, "expected": expected, "actual": actual, "pass": expected == actual])
}
func value() -> String {
  guard let el = area(app) else { return "<missing>" }
  return attribute(el, kAXValueAttribute) as? String ?? "<nil>"
}
func select(_ needle: String) -> Bool {
  guard let el = area(app) else { return false }
  AXUIElementSetAttributeValue(el, kAXFocusedAttribute as CFString, kCFBooleanTrue)
  let range = (value() as NSString).range(of: needle)
  guard range.location != NSNotFound else { return false }
  var cf = CFRange(location: range.location, length: range.length)
  let result = AXUIElementSetAttributeValue(
    el, kAXSelectedTextRangeAttribute as CFString, AXValueCreate(.cfRange, &cf)!)
  wait(0.15)
  let actual = attribute(el, kAXSelectedTextAttribute) as? String ?? "<nil>"
  record("select." + needle, needle, actual)
  return result == .success && actual == needle
}
let board = NSPasteboard.general
let saved =
  board.pasteboardItems?.map { item in
    item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
  } ?? []
defer {
  board.clearContents()
  board.writeObjects(
    saved.map { values in
      let item = NSPasteboardItem()
      for (type, data) in values { item.setData(data, forType: type) }
      return item
    })
}
NSRunningApplication(processIdentifier: pid)?.activate(options: [])
wait()
let original = value()
if select("海🌊") {
  board.clearContents()
  key(8)
  record("real-key.plain-copy", "海🌊", board.string(forType: .string) ?? "<nil>")
  key(7)
  record("real-key.cut", original.replacingOccurrences(of: "海🌊", with: ""), value())
  key(6)
  record("real-key.undo-cut", original, value())
  key(6, true)
  record("real-key.redo-cut", original.replacingOccurrences(of: "海🌊", with: ""), value())
  key(6)
}
if select("alpha") {
  board.clearContents()
  key(8)
  record("real-key.code-copy", "alpha", board.string(forType: .string) ?? "<nil>")
}
if select("北极星") {
  board.clearContents()
  key(8)
  record("real-key.table-text-copy", "北极星", board.string(forType: .string) ?? "<nil>")
}
key(46, true)
record("real-key.source-toggle", "true", String(value().contains("```swift")))
if select("alpha") {
  board.clearContents()
  key(8)
  record("real-key.source-copy", "alpha", board.string(forType: .string) ?? "<nil>")
}
key(46, true)
func press(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
  for down in [true, false] {
    let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
    e.flags = flags
    e.postToPid(pid)
  }
  wait()
}
if select("Alpha") {
  let before = value()
  press(124, .maskShift)
  let selected = area(app).flatMap { attribute($0, kAXSelectedTextAttribute) as? String } ?? "<nil>"
  record("real-key.shift-arrow-selection", "Alpha ", selected)
  record("real-key.shift-arrow-no-edit", before, value())
}
if select("alpha") {
  let before = value()
  press(48)
  record("real-key.code-tab-inserts-indent", "true", String(value() != before))
  if value() != before { key(6) }
}
if select("北极星") {
  press(48)
  let el = area(app)!
  var cf = CFRange()
  if let range = attribute(el, kAXSelectedTextRangeAttribute) {
    AXValueGetValue(range as! AXValue, .cfRange, &cf)
  }
  let text = value() as NSString
  record(
    "real-key.table-tab-next-cell", "Beta",
    cf.location < text.length
      ? text.substring(from: cf.location).components(separatedBy: "\n").first ?? "" : "<end>")
  press(48, .maskShift)
  var back = CFRange()
  if let range = attribute(el, kAXSelectedTextRangeAttribute) {
    AXValueGetValue(range as! AXValue, .cfRange, &back)
  }
  record(
    "real-key.table-shift-tab-previous", "北极星",
    back.location < text.length
      ? text.substring(from: back.location).components(separatedBy: "\n").first ?? "" : "<end>")
}
func findStatic(_ el: AXUIElement) -> AXUIElement? {
  if attribute(el, kAXRoleAttribute) as? String == kAXStaticTextRole,
    attribute(el, kAXValueAttribute) as? String == "Alpha 海🌊 Beta"
      || attribute(el, kAXTitleAttribute) as? String == "Alpha 海🌊 Beta"
  {
    return el
  }
  for child in attribute(el, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
    if let f = findStatic(child) { return f }
  }
  return nil
}
func copyMenu(_ el: AXUIElement) -> AXUIElement? {
  if attribute(el, kAXRoleAttribute) as? String == kAXMenuItemRole,
    ["复制", "Copy"].contains(
      attribute(el, kAXTitleAttribute) as? String ?? attribute(el, kAXValueAttribute) as? String
        ?? "")
  {
    return el
  }
  for child in attribute(el, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
    if let f = copyMenu(child) { return f }
  }
  return nil
}
if select("Alpha"), let word = findStatic(app), let pos = attribute(word, kAXPositionAttribute),
  let size = attribute(word, kAXSizeAttribute)
{
  var point = CGPoint.zero
  var dimensions = CGSize.zero
  AXValueGetValue(pos as! AXValue, .cgPoint, &point)
  AXValueGetValue(size as! AXValue, .cgSize, &dimensions)
  point.x += 4
  point.y += dimensions.height / 2
  for type in [CGEventType.rightMouseDown, .rightMouseUp] {
    let e = CGEvent(
      mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .right)!
    e.postToPid(pid)
  }
  wait(0.3)
  let item = copyMenu(app)
  record("real-rightclick.copy-item-visible", "true", String(item != nil))
  if let item {
    board.clearContents()
    AXUIElementPerformAction(item, kAXPressAction as CFString)
    wait()
    record("real-rightclick.copy", "Alpha", board.string(forType: .string) ?? "<nil>")
  }
  press(53)
}
if select("Alpha") {
  key(40)
  func urlField(_ el: AXUIElement) -> AXUIElement? {
    if attribute(el, kAXRoleAttribute) as? String == kAXTextFieldRole { return el }
    for child in attribute(el, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
      if let field = urlField(child) { return field }
    }
    return nil
  }
  if let field = urlField(app) {
    AXUIElementSetAttributeValue(
      field, kAXValueAttribute as CFString, "https://example.org" as CFString)
    AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    var selection = CFRange(location: 0, length: 19)
    AXUIElementSetAttributeValue(
      field, kAXSelectedTextRangeAttribute as CFString, AXValueCreate(.cfRange, &selection)!)
    wait()
    board.clearContents()
    key(8)
    record("real-link.copy", "https://example.org", board.string(forType: .string) ?? "<nil>")
    let before = value()
    key(7)
    record("real-link.cut-field", "", attribute(field, kAXValueAttribute) as? String ?? "<missing>")
    record("real-link.cut-body-unchanged", before, value())
    key(6)
    record(
      "real-link.undo", "https://example.org",
      attribute(field, kAXValueAttribute) as? String ?? "<missing>")
    AXUIElementSetAttributeValue(
      field, kAXSelectedTextRangeAttribute as CFString, AXValueCreate(.cfRange, &selection)!)
    board.clearContents()
    board.setString("https://new.example", forType: .string)
    key(9)
    record(
      "real-link.paste", "https://new.example",
      attribute(field, kAXValueAttribute) as? String ?? "<missing>")
    record("real-link.paste-body-unchanged", before, value())
    press(53)
  } else {
    record("real-link.field-visible", "true", "false")
  }
}
try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys]).write(
  to: URL(fileURLWithPath: CommandLine.arguments[2]))
print(
  "Keyboard checks", rows.count, "mismatches", rows.filter { $0["pass"] as? Bool == false }.count)
