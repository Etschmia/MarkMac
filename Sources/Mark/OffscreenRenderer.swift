import AppKit
import MarkCore
import WebKit

/// Unsichtbare Vorschau für Export und Druck: rendert immer hell, in fester Breite,
/// mit eingefärbtem Code und Mermaid-Diagrammen – unabhängig vom aktuellen Ansichtsmodus.
@MainActor
final class OffscreenRenderer: NSObject, WKNavigationDelegate {
    let webView: WKWebView
    private var loadContinuation: CheckedContinuation<Void, Error>?

    override init() {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(MarkSchemeHandler(), forURLScheme: MarkSchemeHandler.scheme)
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 1200), configuration: config)
        webView.appearance = NSAppearance(named: .aqua)
        super.init()
        webView.navigationDelegate = self
    }

    /// Rendert den Text je nach Art des Dokuments und liefert den Inhalt von `<main>` (ohne Seitenrahmen).
    /// Mit `exportURL` werden relative Verweise auf den Ordner der Zieldatei umgerechnet.
    func render(markdown: String, kind: DocumentKind, documentURL: URL?, exportURL: URL? = nil) async throws -> String {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            loadContinuation = continuation
            webView.load(URLRequest(url: URL(string: "mark://app/preview.html")!))
        }
        let output = MarkdownRenderer.render(markdown, as: kind)
        let script = """
        Mark.setPalette(css);
        Mark.setAppearance("light");
        Mark.setBase(base);
        await Mark.update(html, options);
        return Mark.renderedHTML(paths);
        """
        let result = try await webView.callAsyncJavaScript(
            script,
            arguments: [
                "css": Theme.palette.css(),
                "base": MarkSchemeHandler.baseURL(forDocumentAt: documentURL),
                "html": output.html,
                "options": ["mermaid": output.containsMermaid, "code": output.containsHighlightableCode],
                "paths": Self.relocationPaths(documentURL: documentURL, exportURL: exportURL),
            ],
            contentWorld: .page
        )
        return result as? String ?? output.html
    }

    /// Quell- und Zielordner als file:-URLs; leer, wenn nichts umzurechnen ist.
    static func relocationPaths(documentURL: URL?, exportURL: URL?) -> [String: String] {
        guard let documentURL, let exportURL else { return [:] }
        func directory(_ url: URL) -> String {
            let dir = url.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath().absoluteString
            return dir.hasSuffix("/") ? dir : dir + "/"
        }
        return ["from": directory(documentURL), "to": directory(exportURL)]
    }

    /// Stylesheet der Vorschau aus dem App-Bündel (für den Export eingebettet).
    static func stylesheet() -> String {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("web/preview.css"),
              let css = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return css
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loadContinuation?.resume()
        loadContinuation = nil
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // Ohne dies wartete ein laufender Export für immer auf das Laden der Seite.
        loadContinuation?.resume(throwing: CocoaError(.fileWriteUnknown))
        loadContinuation = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loadContinuation?.resume(throwing: error)
        loadContinuation = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loadContinuation?.resume(throwing: error)
        loadContinuation = nil
    }
}
