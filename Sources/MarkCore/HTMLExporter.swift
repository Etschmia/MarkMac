import Foundation

/// Baut eine eigenständige HTML-Datei: eingebettetes CSS, keine Skripte, keine externen
/// Abhängigkeiten. Der Inhalt kommt aus der Vorschau (eingefärbter Code, Diagramme als SVG).
public enum HTMLExporter {
    public static func document(title: String, body: String, stylesheet: String, palette: Palette = .standard) -> String {
        """
        <!DOCTYPE html>
        <html lang="de">
        <head>
        <meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="\(contentSecurityPolicy)">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="generator" content="Mark">
        <title>\(escape(title))</title>
        <style>
        \(palette.css())
        \(stylesheet)
        \(exportCSS)
        </style>
        </head>
        <body>
        <main class="markdown-body">
        \(stripSourcePositions(body).trimmingCharacters(in: .whitespacesAndNewlines))
        </main>
        </body>
        </html>

        """
    }

    /// Die exportierte Datei enthält rohes HTML aus dem Dokument. Die Richtlinie verbietet
    /// jede Skriptausführung (auch Eventhandler und `javascript:`-Links), Formulare,
    /// eingebettete Seiten und Verbindungen; Bilder und Medien bleiben erlaubt.
    public static let contentSecurityPolicy =
        "default-src 'none'; script-src 'none'; style-src 'unsafe-inline'; img-src * data: blob:; "
        + "media-src *; font-src data:; base-uri 'none'; form-action 'none'; frame-src 'none'"

    /// Diagramme werden hell gerendert; im dunklen Modus bekommen sie eine helle Fläche.
    static let exportCSS = """
    @media (prefers-color-scheme: dark) {
      .mermaid-diagram svg { background: #FAF9F5; border-radius: 8px; padding: 12px; }
    }
    """

    /// Entfernt die `data-sourcepos`-Attribute, die nur für den synchronen Bildlauf da sind.
    public static func stripSourcePositions(_ html: String) -> String {
        html.replacingOccurrences(of: #" data-sourcepos="[^"]*""#, with: "", options: .regularExpression)
    }

    /// Titel: erste Überschrift erster Ebene, sonst der Dateiname.
    public static func title(fromMarkdown markdown: String, fallback: String) -> String {
        for line in markdown.split(separator: "\n", omittingEmptySubsequences: true).prefix(200) {
            let trimmed = line.drop(while: { $0 == " " })
            if trimmed.hasPrefix("# ") {
                let text = trimmed.dropFirst(2).trimmingCharacters(in: .whitespaces)
                    .replacingOccurrences(of: #"[*_`]"#, with: "", options: .regularExpression)
                if !text.isEmpty { return text }
            }
        }
        return fallback
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
