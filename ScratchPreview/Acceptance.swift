import AppKit
import WebKit

extension PreviewHost {
    func js(_ script: String, _ arguments: [String:Any] = [:]) async throws -> Any? {
        try await web.callAsyncJavaScript("const editor=window.previewEditor;" + script, arguments: arguments, in: nil, contentWorld: .page)
    }
    func until(_ script: String) async throws {
        for _ in 0..<200 {
            if try await js(script) as? Bool == true { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        throw PreviewError("Timed out: " + script)
    }
    func require(_ condition: Bool, _ message: String) throws {
        guard condition else { throw PreviewError(message) }
    }
    func runTests() async {
        var results: [String] = []
        var findings: [String] = []
        do {
            try await until("return !!editor && editor.state.doc.textContent.includes('Preview acceptance')")
            results.append("Original React editor mounted in native WKWebView")
            try await until("return [...document.querySelectorAll('img')].some(img=>img.alt==='Preview image' && img.naturalWidth===1)")
            results.append("Copied local image resolves inside trial root")
            let rendered = try await js("""
                return document.querySelectorAll('table tr').length===3 &&
                    document.querySelectorAll('ul').length>=3 &&
                    getComputedStyle(document.querySelector('ul')).paddingInlineStart==='18.75px' &&
                    getComputedStyle(document.querySelector('blockquote')).fontStyle==='italic' &&
                    document.querySelector('pre code')?.textContent.includes('let star') &&
                    !!document.querySelector('a[href="https://example.org"]');
                """) as? Bool
            try require(rendered == true, "Markdown matrix did not match original presentation")
            results.append("Native Markdown matrix: lists, table, quote, code, link")
            // The same native Edit menu responder chain used by physical Cmd-C/V.
            let clipboard = NSPasteboard.general.pasteboardItems?.map { item in item.types.compactMap { type in item.data(forType:type).map{(type,$0)} } } ?? []
            defer {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects(clipboard.map { values in let item=NSPasteboardItem(); for (type,data) in values {item.setData(data,forType:type)}; return item })
            }
            window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps:true); window.makeFirstResponder(web)
            try await Task.sleep(nanoseconds:200_000_000)
            _ = try await js("editor.commands.focus();let from=0;editor.state.doc.descendants((n,p)=>{if(n.isText && n.text.includes('North'))from=p+n.text.indexOf('North')});editor.commands.setTextSelection({from,to:from+5})")
            let copied = try await js("const d=new DataTransfer();editor.view.dom.dispatchEvent(new ClipboardEvent('copy',{clipboardData:d,bubbles:true,cancelable:true}));return d.getData('text/plain')") as? String
            try require(copied?.contains("North") == true, "Original clipboard selection missing")
            try await Task.sleep(nanoseconds: 600_000_000)
            print("NATIVE_COPY", NSApp.sendAction(NSSelectorFromString("copy:"), to:nil, from:nil), window.firstResponder as Any)
            for _ in 0..<40 {
                if NSPasteboard.general.string(forType:.string)?.contains("North") == true {break}
                try await Task.sleep(nanoseconds:25_000_000)
            }
            try require(NSPasteboard.general.string(forType:.string)?.contains("North") == true, "Native Copy menu failed")
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString("Polar",forType:.string)
            _ = NSApp.sendAction(NSSelectorFromString("paste:"), to:nil, from:nil)
            try await until("return editor.state.doc.textContent.includes('Polar')")
            _ = try await js("editor.commands.undo()")
            try await until("return editor.state.doc.textContent.includes('North') && !editor.state.doc.textContent.includes('Polar')")
            _ = try await js("editor.commands.redo()")
            try await until("return editor.state.doc.textContent.includes('Polar')")
            _ = try await js("await window.previewFlush()")
            let saved = try String(contentsOf: store.note(current!.path), encoding:.utf8)
            try require(saved.contains("Polar") && saved.contains("https://example.org/code"), "Save lost text or code-link target")
            try await until("return !!document.querySelector('a[href=\"https://example.org/code\"] code')")
            results.append("Native copy/paste menu, selection, undo/redo and copy save")
            let first = current!.path
            let second = try store.list()[1]["path"]!
            _ = try await js("await window.previewLoad(path)",["path":second])
            try await until("return editor.state.doc.textContent.includes('Second copy')")
            _ = try await js("await window.previewLoad(path)",["path":first])
            try await until("return editor.state.doc.textContent.includes('Polar')")
            _ = try await js("await Promise.all([window.previewLoad(second),window.previewLoad(first)])",["second":second,"first":first])
            try await until("return editor.state.doc.textContent.includes('Polar')")
            results.append("Switch/reopen and rapid copy navigation preserve edits")
            for (family, token) in [("serif","Georgia"),("monospace","SF Mono"),("system-sans","Segoe UI")] {
                _ = try await js("await window.previewFont(family)", ["family":family])
                try await until("return getComputedStyle(document.querySelector('.ProseMirror')).fontFamily.includes('" + token + "')")
            }
            _ = try await js("await window.previewChineseFont('PingFang SC')")
            try await until("return [...document.fonts].some(f=>f.family.includes('Scratch Chinese Text') && f.status==='loaded')")
            _ = try await js("await window.previewChineseFont('')")
            results.append("Original Sans/Serif/Mono and Unicode-range Chinese FontFace")
            try await until("return document.querySelector('.mermaid-diagram svg')!==null")
            results.append("Original beautiful-mermaid diagram rendering")
            let independent = try store.json("settings.json",fallback:[:]) as? [String:Any]
            try require(independent?["editorFont"] != nil,"Independent settings not persisted")
            results.append("Independent appearance settings persisted")
            for item in try store.list().dropFirst(2) {
                let path=item["path"]!
                _ = try await js("await window.previewLoad(path)",["path":path])
                try await until("return editor.state.doc.textContent.length>0")
                try await Task.sleep(nanoseconds:100_000_000)
                let readback = try await js("""
                    const md=editor.storage.markdown.manager;
                    const source=editor.state.doc;
                    const parsed=editor.schema.nodeFromJSON(md.parse(md.serialize(editor.getJSON())));
                    const links=doc=>{const out=[];doc.descendants(n=>n.marks.forEach(m=>{if(m.type.name==='link')out.push(m.attrs.href)}));return [...new Set(out)].sort().join('\\n')};
                    const text=doc=>{const out=[];doc.descendants(n=>{if(n.isTextblock){const t=n.type.spec.code?n.textContent:n.textContent.replaceAll(String.fromCharCode(160),' ').trim();if(t)out.push(t)}});return JSON.stringify(out)}; return {valid:text(source)===text(parsed) && links(source)===links(parsed),source:text(source),parsed:text(parsed),linksBefore:links(source),linksAfter:links(parsed)};
                    """) as? [String:Any]
                if readback?["valid"] as? Bool != true {
                    try store.writeJSON("readback-difference.json",readback ?? [:])
                    let original=try String(contentsOf:store.note(path),encoding:.utf8)
                    _ = try await js("editor.commands.insertContentAt(editor.state.doc.content.size,{type:'paragraph',content:[{type:'text',text:'Trial change'}]})")
                    let blocked=try await js("try{await window.previewFlush();return false}catch{return true}") as? Bool
                    try require(blocked==true,"Unsafe reference save was not blocked")
                    try require(try String(contentsOf:store.note(path),encoding:.utf8)==original,"Unsafe save changed the copy")
                    _ = try await js("editor.commands.undo()")
                    findings.append("Reference serialization changes text/link targets; host blocked the copy write")
                } else {
                    _ = try await js("await window.previewFlush()")
                }
            }
            results.append("Imported copies: safe readback or explicit rejection of unsafe reference serialization")
            // Reject traversal, non-imported writes and original file paths.
            for path in [store.root.deletingLastPathComponent().appendingPathComponent("original.md").path, store.root.appendingPathComponent("settings.json").path] {
                do {try store.save(path,"BAD"); throw PreviewError("Out-of-scope write accepted")}
                catch let error as PreviewError {try require(error.message != "Out-of-scope write accepted", error.message)}
            }
            let outside=store.root.deletingLastPathComponent().appendingPathComponent("outside-sentinel.md")
            try "sentinel".write(to:outside,atomically:true,encoding:.utf8)
            defer {try? FileManager.default.removeItem(at:outside)}
            let link=store.root.appendingPathComponent("escape.md")
            try FileManager.default.createSymbolicLink(at:link,withDestinationURL:outside)
            defer {try? FileManager.default.removeItem(at:link)}
            do {_ = try store.scoped(link.path);throw PreviewError("Symlink escape accepted")}
            catch let error as PreviewError {try require(error.message != "Symlink escape accepted",error.message)}
            try require(try String(contentsOf:outside,encoding:.utf8)=="sentinel","Original sentinel changed")
            results.append("Outside-root, unregistered and symlink writes rejected")
            if let path=ProcessInfo.processInfo.environment["SOUNDINK_PREVIEW_SNAPSHOT"] {
                let image=try await web.takeSnapshot(configuration:nil)
                if let tiff=image.tiffRepresentation,let bitmap=NSBitmapImageRep(data:tiff) {
                    try bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:path))
                }
            }
            try store.writeJSON("acceptance.json",["passed":results,"findings":findings,"status":findings.isEmpty ? "passed" : "passed_with_findings"])
            print("SCRATCH PREVIEW PASS: " + results.joined(separator:"; "))
            exit(0)
        } catch {
            try? store.writeJSON("acceptance.json",["passed":results,"status":"failed","error":error.localizedDescription])
            let debug = try? await js("return {textLength:editor?.state.doc.textContent.length,editorPresent:!!editor,rootPresent:!!document.querySelector('.preview-shell')}")
            print("SCRATCH PREVIEW DEBUG", debug as Any)
            print("SCRATCH PREVIEW FAIL: " + error.localizedDescription)
            exit(1)
        }
    }
}
