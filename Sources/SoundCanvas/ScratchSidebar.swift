import SwiftUI
import WebKit

/// Only display fields cross into WebKit. Swift owns the current draft, file URLs and actions.
struct SidebarState: Encodable, Equatable {
    struct Row: Encodable, Equatable {
        let id: String
        let title: String
        let detail: String
        let time: String
        let pinned: Bool
    }

    var rows: [Row]
    let selected: String?
    let active: String?
    let dark: Bool
    let locked: Bool
    let showing: Bool
    let query: String
    let searching: Bool
    let focus: Int
    let listFocus: Int
    var epoch = 0

    enum Action: String { case start, search, query, escape, select, enter, menu }

    func validate(_ body: [String: Any]) -> (Action, String)? {
        guard !locked, let raw = body["action"] as? String, let action = Action(rawValue: raw),
              body["epoch"] as? Int == epoch, let value = body["value"] as? String else { return nil }
        switch action {
        case .menu, .select, .enter:
            guard !searching, rows.contains(where: { $0.id == value }) else { return nil }
        case .query:
            guard showing else { return nil }
        case .start, .search, .escape:
            guard value.isEmpty else { return nil }
        }
        return (action, value)
    }
}

struct ScratchSidebar: NSViewRepresentable {
    var resource = Bundle.main.url(forResource: "Sidebar", withExtension: "html")
    var state: SidebarState
    let perform: (SidebarState.Action, String) -> Void
    let fallback: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let bridge = context.coordinator
        config.userContentController.add(bridge, name: "sidebar")
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = bridge
        web.setAccessibilityLabel("Scratch 日记侧栏")
        bridge.web = web
        guard let url = resource,
              let html = try? String(contentsOf: url, encoding: .utf8) else {
            DispatchQueue.main.async { bridge.fail() }
            return web
        }
        web.loadHTMLString(html, baseURL: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak bridge] in
            if bridge?.ready == false { bridge?.fail() }
        }
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        let bridge = context.coordinator
        bridge.parent = self
        bridge.render()
    }

    static func dismantleNSView(_ web: WKWebView, coordinator: Coordinator) {
        coordinator.web = nil
        web.navigationDelegate = nil
        web.configuration.userContentController.removeScriptMessageHandler(forName: "sidebar")
        web.stopLoading()
    }

    @MainActor final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var parent: ScratchSidebar
        weak var web: WKWebView?
        var ready = false
        private var last: SidebarState?
        private var initialLoad = true

        init(_ parent: ScratchSidebar) { self.parent = parent }

        func render() {
            guard ready, let web else { return }
            var state = parent.state
            state.epoch = last?.epoch ?? 0
            guard state != last else { return }
            // Ignore queued actions from a previous recording, query session or selection.
            if last?.locked != state.locked || last?.showing != state.showing || last?.selected != state.selected {
                state.epoch += 1
            }
            let requestFocus = (state.showing && state.focus != last?.focus)
                || (last != nil && state.listFocus != last?.listFocus)
            // Selection and recording status changes do not need another copy of the diary library.
            let updateRows = last?.rows != state.rows
            last = state
            if !updateRows { state.rows = [] }
            if requestFocus { web.window?.makeFirstResponder(web) }
            web.underPageBackgroundColor = NSColor(Ink(dark: state.dark).sidebar)
            do {
                let data = try JSONEncoder().encode(state)
                let payload = try JSONSerialization.jsonObject(with: data)
                web.callAsyncJavaScript("window.renderSidebar(state, updateRows)",
                                        arguments: ["state": payload, "updateRows": updateRows],
                                        in: nil, in: .page) { [weak self] result in
                    if case .failure = result { self?.fail() }
                }
            } catch { fail() }
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, message.webView === web,
                  let body = message.body as? [String: Any] else { return }
            if !ready && body["action"] as? String == "ready" {
                ready = true
                render()
            } else if let (action, value) = last?.validate(body) {
                parent.perform(action, value)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let allow = initialLoad && action.targetFrame?.isMainFrame == true &&
                action.request.url?.absoluteString == "about:blank"
            if allow { initialLoad = false }
            decisionHandler(allow ? .allow : .cancel)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { fail() }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { fail() }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) { fail() }

        func fail() {
            guard web != nil else { return }
            web = nil
            parent.fallback()
        }
    }
}

@MainActor
final class SidebarMenu: NSObject {
    private let pin: () -> Void
    private let copy: () -> Void

    init(pin: @escaping () -> Void, copy: @escaping () -> Void) {
        self.pin = pin
        self.copy = copy
    }

    func show(pinned: Bool, canCopy: Bool) {
        let menu = NSMenu()
        menu.addItem(withTitle: pinned ? "取消置顶" : "置顶", action: #selector(toggle), keyEquivalent: "").target = self
        if canCopy {
            menu.addItem(withTitle: "复制文件路径", action: #selector(copyFile), keyEquivalent: "").target = self
        }
        _ = withExtendedLifetime(self) {
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
    }

    @objc private func toggle() { pin() }
    @objc private func copyFile() { copy() }
}
