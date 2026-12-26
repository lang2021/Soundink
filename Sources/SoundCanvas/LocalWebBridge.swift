import WebKit

/// Only a bundled, offline page may use this channel. Each view has a separate handler.
@MainActor
class LocalWebBridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    private(set) weak var web: WKWebView?
    private(set) var ready = false
    private var initialLoad = true

    func render() {}
    func receive(_ body: [String: Any]) {}
    func fallback() {}

    final func makeView(resource: URL?, name: String, label: String) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(self, name: name)
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.setAccessibilityLabel(label)
        self.web = web
        guard let url = resource,
              let html = try? String(contentsOf: url, encoding: .utf8) else {
            DispatchQueue.main.async { self.fail() }
            return web
        }
        web.loadHTMLString(html, baseURL: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            if self?.ready == false { self?.fail() }
        }
        return web
    }

    final func detach(_ web: WKWebView) {
        self.web = nil
        web.navigationDelegate = nil
        web.configuration.userContentController.removeAllScriptMessageHandlers()
        web.stopLoading()
    }

    final func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let web, message.frameInfo.isMainFrame, message.webView === web,
              let body = message.body as? [String: Any] else { return }
        if ready { receive(body) }
        else if body["action"] as? String == "ready" {
            ready = true
            render()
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
        fallback()
    }
}
