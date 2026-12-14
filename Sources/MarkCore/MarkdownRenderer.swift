import Foundation
import cmark_gfm
import cmark_gfm_extensions

/// Markdown → HTML mit cmark-gfm (GitHub-Variante): Tabellen, Checklisten, Durchstreichen,
/// Autolinks, Fußnoten. Rohes HTML bleibt erlaubt, gefährliche Tags (`<script>`, `<iframe>` …)
/// entschärft der `tagfilter` wie bei GitHub.
public enum MarkdownRenderer {
    public struct Output: Sendable, Equatable {
        public var html: String
        /// Enthält mindestens einen ```mermaid-Block. Nur dann lädt die Vorschau Mermaid.
        public var containsMermaid: Bool
        /// Enthält Codeblöcke mit Sprachangabe (für Syntax-Highlighting).
        public var containsHighlightableCode: Bool
    }

    private static let extensionNames = ["table", "strikethrough", "tasklist", "autolink", "tagfilter"]

    private static let registerExtensions: Void = {
        cmark_gfm_core_extensions_ensure_registered()
    }()

    /// Vorschau je nach Inhalt: Markdown, der Text Zeichen für Zeichen oder ein Codeblock.
    public static func render(_ text: String, as kind: DocumentKind) -> Output {
        switch kind {
        case .markdown: render(text)
        case .plain: renderPlain(text)
        case .code(let language): renderCode(text, language: language)
        }
    }

    /// Einfacher Text ist kein HTML: Tags bleiben sichtbar und laden nichts nach. Abstände und
    /// Zeilenumbrüche erhält das Stylesheet.
    static func renderPlain(_ text: String) -> Output {
        let html = text.isEmpty ? "" : "<div class=\"text-file\" \(sourcePosition(of: text))>\(escaped(text))</div>\n"
        return Output(html: html, containsMermaid: false, containsHighlightableCode: false)
    }

    /// Ein ganzer Quelltext als ein Codeblock.
    static func renderCode(_ text: String, language: CodeLanguage) -> Output {
        guard !text.isEmpty else { return Output(html: "", containsMermaid: false, containsHighlightableCode: false) }
        return Output(
            html: "<pre class=\"source\" \(sourcePosition(of: text))><code class=\"language-\(language.name)\">\(escaped(text))</code></pre>\n",
            containsMermaid: false,
            containsHighlightableCode: true
        )
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\r\n", with: "\n")
    }

    /// `data-sourcepos` über alle Zeilen, damit der synchrone Bildlauf wie bei Markdown
    /// funktioniert. Der letzte Umbruch beginnt keine weitere Zeile. UTF-8 statt `hasSuffix`:
    /// Für Swift ist CRLF ein einziges Zeichen.
    private static func sourcePosition(of text: String) -> String {
        let lines = LineIndex(text).lineCount - (text.utf8.last == 0x0A ? 1 : 0)
        return "data-sourcepos=\"1:1-\(lines):1\""
    }

    /// - Parameter sourcePositions: schreibt `data-sourcepos="Zeile:Spalte-Zeile:Spalte"` an
    ///   jeden Block; die Vorschau nutzt das für den synchronen Bildlauf.
    public static func render(_ markdown: String, sourcePositions: Bool = true) -> Output {
        _ = registerExtensions

        var options = CMARK_OPT_UNSAFE | CMARK_OPT_FOOTNOTES
        if sourcePositions { options |= CMARK_OPT_SOURCEPOS }

        guard let parser = cmark_parser_new(options) else {
            return Output(html: "", containsMermaid: false, containsHighlightableCode: false)
        }
        defer { cmark_parser_free(parser) }

        for name in extensionNames {
            if let ext = cmark_find_syntax_extension(name) {
                cmark_parser_attach_syntax_extension(parser, ext)
            }
        }

        var source = markdown
        source.withUTF8 { buffer in
            buffer.withMemoryRebound(to: CChar.self) { chars in
                cmark_parser_feed(parser, chars.baseAddress, chars.count)
            }
        }

        guard let document = cmark_parser_finish(parser) else {
            return Output(html: "", containsMermaid: false, containsHighlightableCode: false)
        }
        defer { cmark_node_free(document) }

        let (mermaid, code) = scanCodeBlocks(document)

        guard let rendered = cmark_render_html(document, options, cmark_parser_get_syntax_extensions(parser)) else {
            return Output(html: "", containsMermaid: mermaid, containsHighlightableCode: code)
        }
        defer { free(rendered) }

        return Output(html: String(cString: rendered), containsMermaid: mermaid, containsHighlightableCode: code)
    }

    private static func scanCodeBlocks(_ document: UnsafeMutablePointer<cmark_node>) -> (mermaid: Bool, code: Bool) {
        guard let iterator = cmark_iter_new(document) else { return (false, false) }
        defer { cmark_iter_free(iterator) }
        var mermaid = false
        var code = false
        while true {
            let event = cmark_iter_next(iterator)
            if event == CMARK_EVENT_DONE { break }
            guard event == CMARK_EVENT_ENTER, let node = cmark_iter_get_node(iterator),
                  cmark_node_get_type(node) == CMARK_NODE_CODE_BLOCK,
                  let info = cmark_node_get_fence_info(node)
            else { continue }
            let language = String(cString: info).split(separator: " ").first.map(String.init)?.lowercased() ?? ""
            if language == "mermaid" { mermaid = true }
            else if !language.isEmpty { code = true }
            if mermaid && code { break }
        }
        return (mermaid, code)
    }
}
