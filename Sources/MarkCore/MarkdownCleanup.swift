import Foundation

/// Nacharbeit an erzeugtem Markdown, gemeinsam für die Import-Konverter.
enum MarkdownCleanup {
    /// Fasst mehrere Leerzeilen zwischen Blöcken zu einer zusammen. Inhalte umzäunter
    /// Codeblöcke (``` bzw. ~~~, auch eingerückt oder im Zitat) bleiben unverändert –
    /// dort sind Leerzeilen Teil des Codes.
    static func collapseBlankLines(_ markdown: String) -> String {
        var output: [Substring] = []
        var fence: (char: Character, length: Int)?
        var previousBlank = false
        for line in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
            if let marker = fenceMarker(line) {
                if let open = fence {
                    if marker.char == open.char, marker.length >= open.length, marker.isBare { fence = nil }
                } else {
                    fence = (marker.char, marker.length)
                }
                output.append(line)
                previousBlank = false
                continue
            }
            if fence == nil, line.isEmpty {
                if previousBlank { continue }
                previousBlank = true
            } else {
                previousBlank = false
            }
            output.append(line)
        }
        return output.joined(separator: "\n")
    }

    /// Erkennt eine Zaunzeile: optionale Einrückung bzw. `>`-Präfixe, dann ≥ 3 ` oder ~.
    private static func fenceMarker(_ line: Substring) -> (char: Character, length: Int, isBare: Bool)? {
        var rest = line.drop { $0 == " " || $0 == ">" || $0 == "\t" }
        guard let first = rest.first, first == "`" || first == "~" else { return nil }
        let length = rest.prefix { $0 == first }.count
        guard length >= 3 else { return nil }
        rest = rest.dropFirst(length)
        // Ein Backtick-Zaun darf in der Info-Zeichenkette keine Backticks enthalten.
        if first == "`", rest.contains("`") { return nil }
        return (first, length, rest.trimmingCharacters(in: .whitespaces).isEmpty)
    }
}
