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
NSRunningApplication(processIdentifier: pid)?.activate(options: [])
wait(0.5)
record(
  "rightclick.preview-active", "true",
  String(NSRunningApplication(processIdentifier: pid)?.isActive == true))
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
  for down in [true, false] {
    CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.postToPid(pid)
  }
}
try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys]).write(
  to: URL(fileURLWithPath: CommandLine.arguments[2]))
print(rows)
