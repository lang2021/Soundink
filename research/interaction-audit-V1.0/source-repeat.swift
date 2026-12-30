import ApplicationServices
import Cocoa

let pid = pid_t(CommandLine.arguments[1])!
let app = AXUIElementCreateApplication(pid)
func attr(_ e: AXUIElement, _ n: String) -> CFTypeRef? {
  var v: CFTypeRef?
  AXUIElementCopyAttributeValue(e, n as CFString, &v)
  return v
}
func area(_ e: AXUIElement) -> AXUIElement? {
  if attr(e, kAXRoleAttribute) as? String == kAXTextAreaRole { return e }
  for c in attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { if let x = area(c) { return x } }
  return nil
}
func wait(_ s: Double = 0.3) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
func key(_ c: CGKeyCode, _ shift: Bool = false) {
  for d in [true, false] {
    let e = CGEvent(keyboardEventSource: nil, virtualKey: c, keyDown: d)!
    e.flags = shift ? [.maskCommand, .maskShift] : .maskCommand
    e.postToPid(pid)
  }
  wait()
}
let b = NSPasteboard.general
let saved =
  b.pasteboardItems?.map { i in i.types.compactMap { t in i.data(forType: t).map { (t, $0) } } }
  ?? []
defer {
  b.clearContents()
  b.writeObjects(
    saved.map { values in
      let i = NSPasteboardItem()
      for (t, d) in values { i.setData(d, forType: t) }
      return i
    })
}
var rows = [[String: Any]]()
NSRunningApplication(processIdentifier: pid)?.activate(options: [])
wait()
let initial = (attr(area(app)!, kAXValueAttribute) as? String ?? "").contains("```swift")
for attempt in 1...3 {
  if !(attr(area(app)!, kAXValueAttribute) as? String ?? "").contains("```swift") { key(46, true) }
  let el = area(app)!
  AXUIElementSetAttributeValue(el, kAXFocusedAttribute as CFString, kCFBooleanTrue)
  let range = ((attr(el, kAXValueAttribute) as? String ?? "") as NSString).range(of: "alpha")
  var cf = CFRange(location: range.location, length: range.length)
  AXUIElementSetAttributeValue(
    el, kAXSelectedTextRangeAttribute as CFString, AXValueCreate(.cfRange, &cf)!)
  wait()
  b.clearContents()
  key(8)
  rows.append([
    "id": "source-repeat-\(attempt)",
    "active": NSRunningApplication(processIdentifier: pid)?.isActive ?? false,
    "selected": attr(el, kAXSelectedTextAttribute) as? String ?? "<nil>", "expected": "alpha",
    "actual": b.string(forType: .string) ?? "<nil>", "pass": b.string(forType: .string) == "alpha",
  ])
  key(46, true)
}
if initial { key(46, true) }
try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys]).write(
  to: URL(fileURLWithPath: CommandLine.arguments[2]))
print(rows)
