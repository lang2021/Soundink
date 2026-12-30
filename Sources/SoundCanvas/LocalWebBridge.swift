import WebKit

extension Notification.Name {
    static let paperColorsChanged = Notification.Name("SoundCanvas.paperColorsChanged")
}

/// Only a bundled, offline page may use this channel. Each view has a separate handler.
@MainActor
class LocalWebBridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    private(set) weak var web: WKWebView?
    private(set) var ready = false
    private var initialLoad = true
    private var resourceDirectory: URL?
    private var diagramLoading = false

    @objc private func applyColors() {
        guard ready, let web else { return }
        let colors = UserDefaults.standard.dictionary(forKey: "paperColors") as? [String: String] ?? [:]
        web.callAsyncJavaScript("""
            let style = document.getElementById('paper-colors');
            if (!style) {
                style = document.createElement('style');
                style.id = 'paper-colors';
                document.head.append(style);
            }
            style.textContent = ['light', 'dark'].map(mode => {
                const values = keys.map(k => {
                    const color = colors[mode + ':' + k];
                    return /^#[a-f0-9]{6}$/i.test(color) ? '--color-' + k + ':' + color : '';
                });
                return (mode === 'dark' ? 'html.dark' : 'html:not(.dark)') + '{' + values.join(';') + '}';
            }).join('');
            """, arguments: ["colors": colors, "keys": ReadingPreferences.colorKeys], in: nil, in: .page) { _ in }
    }

    func render() {}
    func receive(_ body: [String: Any]) {}
    func fallback() {}

    func configure(_ config: WKWebViewConfiguration) {}
    func load(_ view: WKWebView, resource: URL) -> Bool { false }

    final func makeView(resource: URL?, name: String, label: String) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        configure(config)
        config.userContentController.add(self, name: name)
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.setAccessibilityLabel(label)
        self.web = web
        NotificationCenter.default.addObserver(self, selector: #selector(applyColors),
                                               name: .paperColorsChanged, object: nil)
        guard let url = resource,
              let html = try? String(contentsOf: url, encoding: .utf8) else {
            DispatchQueue.main.async { self.fail() }
            return web
        }
        resourceDirectory = url.deletingLastPathComponent()
        if !load(web, resource: url) { web.loadHTMLString(html, baseURL: nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            if self?.ready == false { self?.fail() }
        }
        return web
    }

    final func detach(_ web: WKWebView) {
        ButtonHint.inWindow(web.window)?.leave(web)
        self.web = nil
        web.navigationDelegate = nil
        web.configuration.userContentController.removeAllScriptMessageHandlers()
        web.stopLoading()
    }

    final func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let web, message.frameInfo.isMainFrame, message.webView === web,
              let body = message.body as? [String: Any] else { return }
        if ready, body["action"] as? String == "diagramEngine", message.name == "manuscript" {
            guard !diagramLoading else { return }
            diagramLoading = true
            guard let file = resourceDirectory?.appending(path: "Mermaid.js"),
                  let script = try? String(contentsOf: file, encoding: .utf8) else {
                diagramLoading = false
                web.evaluateJavaScript("window.diagramEngineReady?.('Mermaid resource missing')")
                return
            }
            web.evaluateJavaScript(script) { [weak self, weak web] _, error in
                self?.diagramLoading = false
                web?.evaluateJavaScript(error == nil ? "window.diagramEngineReady?.()" : "window.diagramEngineReady?.('Mermaid could not load')")
            }
        } else if ready, body["action"] as? String == "buttonHint" {
            guard let text = body["text"] as? String, !text.isEmpty, text.count <= 120,
                  let x = body["x"] as? Double, let y = body["y"] as? Double,
                  let width = body["width"] as? Double, let height = body["height"] as? Double,
                  [x, y, width, height].allSatisfy(\.isFinite), width > 0, height > 0 else {
                ButtonHint.inWindow(web.window)?.leave(web)
                return
            }
            let rect = NSRect(x: x, y: web.isFlipped ? y : web.bounds.height - y - height,
                              width: width, height: height).intersection(web.bounds)
            ButtonHint.inWindow(web.window)?.enter(web, text: text, rect: rect)
        } else if ready { receive(body) }
        else if body["action"] as? String == "ready" {
            ready = true
            applyColors()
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
        guard let view = web else { return }
        ButtonHint.inWindow(view.window)?.leave(view)
        web = nil
        fallback()
    }
}
