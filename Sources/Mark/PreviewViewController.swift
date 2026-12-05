import AppKit
import MarkCore
import WebKit

/// Die Live-Vorschau. Die WKWebView entsteht erst, wenn die Vorschau zum ersten Mal sichtbar
/// wird – im reinen Editor-Modus kostet sie also keine Startzeit.
final class PreviewViewController: NSViewController, WKNavigationDelegate {
    private(set) var webView: WKWebView?
    private var isReady = false
    private var pending: (html: MarkdownRenderer.Output, line: Double?)?
    private var lastSent: MarkdownRenderer.Output?
    /// Zoomfaktor der Vorschau (1 = 100 %), umgesetzt über `pageZoom`.
    private(set) var zoom: Double = Preferences.shared.previewZoom
    private var pinchStartZoom: Double = 1

    /// Meldet die oberste sichtbare Zeile, wenn der Nutzer in der Vorschau scrollt.
    var onScroll: ((Double) -> Void)?
    /// Wird aufgerufen, sobald die Seite bereit ist (erste Darstellung möglich).
    var onReady: (() -> Void)?
    /// Datei des Dokuments für relative Bildpfade.
    var documentURL: URL? {
        didSet { if isReady { sendBase() } }
    }

    override func loadView() {
        let container = AppearanceAwareView(frame: NSRect(x: 0, y: 0, width: 550, height: 760))
        container.wantsLayer = true
        container.onAppearanceChange = { [weak self] in self?.appearanceDidChange() }
        view = container
        appearanceDidChange()
        container.addGestureRecognizer(NSMagnificationGestureRecognizer(target: self, action: #selector(pinch(_:))))
        NotificationCenter.default.addObserver(
            self, selector: #selector(zoomPreferenceDidChange),
            name: Preferences.previewZoomDidChange, object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: Zoom

    /// Seitenzoom ändern; die oberste sichtbare Zeile bleibt stehen.
    func applyZoom(_ value: Double) {
        let value = ZoomLevel.clamp(value)
        guard abs(value - zoom) > 0.0005 else { return }
        zoom = value
        guard let webView else { return }
        if isReady { webView.callAsyncJavaScript("Mark.holdLine()", in: nil, in: .page) }
        webView.pageZoom = value
        if isReady { webView.callAsyncJavaScript("Mark.restoreLine()", in: nil, in: .page) }
    }

    @objc private func zoomPreferenceDidChange() {
        applyZoom(Preferences.shared.previewZoom)
    }

    @objc private func pinch(_ gesture: NSMagnificationGestureRecognizer) {
        switch gesture.state {
        case .began:
            pinchStartZoom = zoom
        case .changed:
            applyZoom(pinchStartZoom * (1 + gesture.magnification))
        case .ended, .cancelled:
            Preferences.shared.previewZoom = zoom
        default:
            break
        }
    }

    private func appearanceDidChange() {
        view.layer?.backgroundColor = Theme.color(.background).resolvedCGColor(for: view.effectiveAppearance)
        if isReady { sendAppearance() }
    }

    var isLoaded: Bool { webView != nil }

    /// Legt die WebView an und lädt die Vorschauseite (einmalig).
    func activate() {
        guard webView == nil else { return }
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(MarkSchemeHandler(), forURLScheme: MarkSchemeHandler.scheme)
        config.userContentController.add(WeakScriptHandler(self), name: "mark")
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.suppressesIncrementalRendering = false

        let web = WKWebView(frame: view.bounds, configuration: config)
        web.translatesAutoresizingMaskIntoConstraints = false
        web.navigationDelegate = self
        web.setValue(false, forKey: "drawsBackground")
        web.underPageBackgroundColor = Theme.color(.background)
        web.allowsBackForwardNavigationGestures = false
        web.allowsLinkPreview = true
        web.allowsMagnification = false
        web.pageZoom = zoom
        view.addSubview(web)
        // Unterhalb der Symbolleiste beginnen, damit nichts verdeckt wird.
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        webView = web

        web.load(URLRequest(url: URL(string: "mark://app/preview.html")!))
    }

    /// Zeigt neuen Inhalt; puffert, bis die Seite bereit ist.
    func show(_ output: MarkdownRenderer.Output, line: Double?) {
        guard isReady, let webView else {
            pending = (output, line)
            return
        }
        lastSent = output
        var options: [String: Any] = ["mermaid": output.containsMermaid, "code": output.containsHighlightableCode]
        if let line { options["line"] = line }
        webView.callAsyncJavaScript(
            "await Mark.update(html, options)",
            arguments: ["html": output.html, "options": options],
            in: nil, in: .page
        ) { result in
            if case .failure(let error) = result {
                NSLog("Mark: Vorschau-Update fehlgeschlagen: \(error)")
            }
        }
    }

    func scroll(toLine line: Double) {
        guard isReady else { return }
        webView?.callAsyncJavaScript("Mark.scrollToLine(line)", arguments: ["line": line], in: nil, in: .page)
    }

    /// Gerenderter Inhalt der Vorschau (für Export).
    func renderedHTML() async -> String? {
        guard isReady, let webView else { return nil }
        return try? await webView.callAsyncJavaScript("return Mark.renderedHTML()", contentWorld: .page) as? String
    }

    // MARK: Nachrichten aus der Seite

    fileprivate func receive(_ body: Any) {
        guard let message = body as? [String: Any], let type = message["type"] as? String else { return }
        switch type {
        case "ready":
            DiagnosticSnapshot.log("Vorschau bereit")
            isReady = true
            sendPalette()
            sendAppearance()
            sendBase()
            if let pending {
                self.pending = nil
                show(pending.html, line: pending.line)
            }
            onReady?()
        case "scroll":
            if let line = message["line"] as? Double { onScroll?(line) }
        default:
            break
        }
    }

    private func sendPalette() {
        webView?.callAsyncJavaScript("Mark.setPalette(css)", arguments: ["css": Theme.palette.css()], in: nil, in: .page)
    }

    private func sendAppearance() {
        let mode = Theme.isDark(view.effectiveAppearance) ? "dark" : "light"
        webView?.callAsyncJavaScript("Mark.setAppearance(mode)", arguments: ["mode": mode], in: nil, in: .page)
        // Mermaid-Diagramme nach Themawechsel neu zeichnen.
        if let lastSent { show(lastSent, line: nil) }
    }

    private func sendBase() {
        webView?.callAsyncJavaScript(
            "Mark.setBase(url)", arguments: ["url": MarkSchemeHandler.baseURL(forDocumentAt: documentURL)],
            in: nil, in: .page
        )
    }

    // MARK: Navigation

    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        if url.scheme == MarkSchemeHandler.scheme, url.host == "app", url.path == "/preview.html",
           action.navigationType == .other || action.navigationType == .reload {
            return decisionHandler(.allow)
        }
        decisionHandler(.cancel)
        guard action.navigationType == .linkActivated else { return }
        open(url)
    }

    private func open(_ url: URL) {
        switch url.scheme?.lowercased() {
        case "http", "https", "mailto":
            NSWorkspace.shared.open(url)
        case MarkSchemeHandler.scheme where url.host == "doc":
            let file = URL(fileURLWithPath: url.path(percentEncoded: false))
            if ["md", "markdown", "html", "htm", "textile"].contains(file.pathExtension.lowercased()) {
                NSDocumentController.shared.openDocument(withContentsOf: file, display: true) { _, _, _ in }
            } else {
                NSWorkspace.shared.open(file)
            }
        default:
            break
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // WebKit-Prozess beendet (Absturz oder vom System beendet): neu laden; sobald die
        // Seite „ready" meldet, wird der zuletzt gezeigte Inhalt erneut gesendet.
        DiagnosticSnapshot.log("Web-Inhaltsprozess beendet, Vorschau wird neu geladen")
        isReady = false
        if let lastSent { pending = (lastSent, nil) }
        webView.load(URLRequest(url: URL(string: "mark://app/preview.html")!))
    }
}

/// Verhindert den Retain-Zyklus WKUserContentController → Handler.
private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: PreviewViewController?
    init(_ target: PreviewViewController) { self.target = target }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.receive(message.body)
    }
}

/// Meldet Wechsel des Erscheinungsbilds (Hell/Dunkel).
final class AppearanceAwareView: NSView {
    var onAppearanceChange: (() -> Void)?
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearanceChange?()
    }
}

extension NSColor {
    func resolvedCGColor(for appearance: NSAppearance) -> CGColor {
        var color = cgColor
        appearance.performAsCurrentDrawingAppearance { color = self.cgColor }
        return color
    }
}
