import Foundation

/// Textile → Markdown (GitHub-Variante). Unterstützt die gebräuchlichen Teile von Textile 2
/// sowie die Redmine-Variante (`<pre><code class="…">`):
///
/// - Blöcke: `h1.`–`h6.`, `p.`, `bq.`, `bc.`, `pre.`, `fnN.`, `notextile.`, `###.` (Kommentar),
///   erweiterte Blöcke mit `..`, Listen (`*`, `#`, verschachtelt und gemischt), Tabellen
///   (`|_. Kopf|`, Ausrichtung), Link-Aliase (`[name]url`)
/// - Inline: `*stark*`, `**fett**`, `_betont_`, `__kursiv__`, `-gelöscht-`, `+eingefügt+`,
///   `^hoch^`, `~tief~`, `??Zitat??`, `%span%`, `@code@`, `"Text":url`, `!bild!`, `!bild!:url`,
///   Fußnotenverweise `[1]`, `==notextile==`, Zeichen wie `(c)` und ` -- `
/// - Attribute wie `(klasse#id)`, `{stil}`, `[sprache]`, `<>=` werden entfernt.
public enum TextileToMarkdown {
    public static func convert(_ textile: String) -> String {
        var lines = textile
            // Diese Zeichen dienen intern als Platzhaltermarken.
            .replacingOccurrences(of: "\u{E000}", with: "")
            .replacingOccurrences(of: "\u{E001}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        // Link-Aliase: Zeilen der Form [name]http://…
        var aliases: [String: String] = [:]
        lines = lines.filter { line in
            if let m = Pattern.alias.firstMatch(in: line, range: line.fullRange) {
                aliases[line.substring(m.range(at: 1))] = line.substring(m.range(at: 2))
                return false
            }
            return true
        }

        let converter = Converter(lines: lines, aliases: aliases)
        let blocks = converter.run()
        var result = blocks.joined(separator: "\n\n")
        while result.contains("\n\n\n") {
            result = result.replacingOccurrences(of: "\n\n\n", with: "\n\n")
        }
        result = result.trimmingCharacters(in: .newlines)
        return result.isEmpty ? "" : result + "\n"
    }

    // MARK: - Blockebene

    private struct Signature {
        var tag: String
        var attributes: String
        var extended: Bool
        var content: String
    }

    private final class Converter {
        let lines: [String]
        let aliases: [String: String]
        var index = 0

        init(lines: [String], aliases: [String: String]) {
            self.lines = lines
            self.aliases = aliases
        }

        func run() -> [String] {
            var blocks: [String] = []
            while index < lines.count {
                let line = lines[index]
                if line.trimmingCharacters(in: .whitespaces).isEmpty {
                    index += 1
                    continue
                }
                if let sig = signature(line) {
                    blocks.append(contentsOf: block(sig))
                } else if isPreHTML(line) {
                    blocks.append(preHTMLBlock())
                } else if isListLine(line) {
                    blocks.append(list())
                } else if isTableLine(line) {
                    blocks.append(table())
                } else {
                    blocks.append(paragraph(collectUntilBlank(first: line)))
                }
            }
            return blocks
        }

        // MARK: Signaturen

        func signature(_ line: String) -> Signature? {
            guard let m = Pattern.blockSignature.firstMatch(in: line, range: line.fullRange) else { return nil }
            return Signature(
                tag: line.substring(m.range(at: 1)),
                attributes: line.substring(m.range(at: 2)),
                extended: line.substring(m.range(at: 3)) == "..",
                content: line.substring(from: NSMaxRange(m.range))
            )
        }

        /// Zeilen bis zur nächsten Leerzeile (die erste Zeile ist schon bekannt).
        func collectUntilBlank(first: String) -> [String] {
            var result = [first]
            index += 1
            while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
                result.append(lines[index])
                index += 1
            }
            return result
        }

        /// Erweiterter Block: bis zu einer Leerzeile, auf die eine neue Blocksignatur folgt.
        func collectExtended(first: String) -> [String] {
            var result = [first]
            index += 1
            while index < lines.count {
                let line = lines[index]
                if line.trimmingCharacters(in: .whitespaces).isEmpty {
                    var next = index + 1
                    while next < lines.count, lines[next].trimmingCharacters(in: .whitespaces).isEmpty { next += 1 }
                    if next >= lines.count || signature(lines[next]) != nil {
                        index = next
                        return trimTrailingBlank(result)
                    }
                }
                result.append(line)
                index += 1
            }
            return trimTrailingBlank(result)
        }

        func trimTrailingBlank(_ lines: [String]) -> [String] {
            var l = lines
            while let last = l.last, last.trimmingCharacters(in: .whitespaces).isEmpty { l.removeLast() }
            return l
        }

        func block(_ sig: Signature) -> [String] {
            if sig.tag == "table" {
                // `table(klasse).` ist nur eine Deklaration; die Zeilen darunter gehören
                // zur Tabelle und gehen an den Tabellenparser.
                index += 1
                return index < lines.count && isTableLine(lines[index]) ? [table()] : []
            }
            let body = sig.extended ? collectExtended(first: sig.content) : collectUntilBlank(first: sig.content)
            switch sig.tag {
            case let t where t.count == 2 && t.hasPrefix("h"):
                let level = Int(String(t.last!)) ?? 1
                return [String(repeating: "#", count: level) + " " + inline(body.joined(separator: " "))]
            case "p":
                return paragraphs(body).map(paragraph)
            case "bq":
                let inner = paragraphs(body).map(paragraph).joined(separator: "\n\n")
                return [inner.components(separatedBy: "\n").map { $0.isEmpty ? ">" : "> " + $0 }.joined(separator: "\n")]
            case "bc", "pre":
                return [fenced(body.joined(separator: "\n"), language: language(from: sig.attributes))]
            case "notextile":
                return [body.joined(separator: "\n")]
            case "###":
                return []
            case let t where t.hasPrefix("fn"):
                let number = String(t.dropFirst(2))
                return ["[^\(number)]: " + paragraph(body)]
            default:
                return [paragraph(body)]
            }
        }

        func paragraphs(_ lines: [String]) -> [[String]] {
            var result: [[String]] = []
            var current: [String] = []
            for line in lines {
                if line.trimmingCharacters(in: .whitespaces).isEmpty {
                    if !current.isEmpty { result.append(current) }
                    current = []
                } else {
                    current.append(line)
                }
            }
            if !current.isEmpty { result.append(current) }
            return result
        }

        /// Absatz: Zeilenumbrüche sind in Textile harte Umbrüche.
        func paragraph(_ lines: [String]) -> String {
            lines.map { inline($0.trimmingCharacters(in: .whitespaces)) }.joined(separator: "  \n")
        }

        func language(from attributes: String) -> String {
            guard let m = Pattern.classAttribute.firstMatch(in: attributes, range: attributes.fullRange) else { return "" }
            let cls = attributes.substring(m.range(at: 1)).split(separator: "#").first.map(String.init) ?? ""
            return cls.split(separator: " ").first.map(String.init)?.replacingOccurrences(of: "language-", with: "") ?? ""
        }

        // MARK: <pre> im Redmine-Stil

        func isPreHTML(_ line: String) -> Bool {
            line.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("<pre")
        }

        func preHTMLBlock() -> String {
            var collected: [String] = []
            while index < lines.count {
                collected.append(lines[index])
                index += 1
                if collected.last!.lowercased().contains("</pre>") { break }
            }
            var raw = collected.joined(separator: "\n")
            var language = ""
            if let m = Pattern.preCodeOpen.firstMatch(in: raw, range: raw.fullRange) {
                language = raw.substring(m.range(at: 1))
                raw = raw.substring(from: NSMaxRange(m.range))
            } else if let m = Pattern.preOpen.firstMatch(in: raw, range: raw.fullRange) {
                raw = raw.substring(from: NSMaxRange(m.range))
            }
            raw = raw.replacingOccurrences(of: #"</code>\s*</pre>\s*$|</pre>\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            if raw.hasPrefix("\n") { raw.removeFirst() }
            if raw.hasSuffix("\n") { raw.removeLast() }
            return fenced(decodeEntities(raw), language: language)
        }

        // MARK: Listen

        func isListLine(_ line: String) -> Bool {
            Pattern.listItem.firstMatch(in: line, range: line.fullRange) != nil
        }

        func list() -> String {
            struct Item { var markers: String; var text: String }
            var items: [Item] = []
            while index < lines.count {
                let line = lines[index]
                if line.trimmingCharacters(in: .whitespaces).isEmpty { break }
                if let m = Pattern.listItem.firstMatch(in: line, range: line.fullRange) {
                    items.append(Item(markers: line.substring(m.range(at: 1)), text: line.substring(from: NSMaxRange(m.range))))
                } else if !items.isEmpty {
                    items[items.count - 1].text += "\n" + line.trimmingCharacters(in: .whitespaces)
                }
                index += 1
            }

            var output: [String] = []
            var counters: [Int] = []
            var widths: [Int] = []   // Markerbreiten der offenen Ebenen
            for item in items {
                let depth = item.markers.count
                if counters.count < depth {
                    counters.append(contentsOf: Array(repeating: 0, count: depth - counters.count))
                } else {
                    counters.removeLast(counters.count - depth)
                }
                counters[depth - 1] += 1
                let ordered = item.markers.last == "#"
                let marker = ordered ? "\(counters[depth - 1]). " : "- "
                // Einrückung: Summe der Markerbreiten der übergeordneten Ebenen.
                if widths.count >= depth { widths.removeLast(widths.count - depth + 1) }
                while widths.count < depth - 1 { widths.append(2) }
                let indent = widths.reduce(0, +)
                widths.append(marker.count)
                let pad = String(repeating: " ", count: indent)
                let textLines = item.text.components(separatedBy: "\n").map { inline($0) }
                var rendered = pad + marker + textLines[0]
                for extra in textLines.dropFirst() {
                    rendered += "  \n" + pad + String(repeating: " ", count: marker.count) + extra
                }
                output.append(rendered)
            }
            return output.joined(separator: "\n")
        }

        // MARK: Tabellen

        func isTableLine(_ line: String) -> Bool {
            Pattern.tableRow.firstMatch(in: line, range: line.fullRange) != nil
        }

        func table() -> String {
            struct Cell { var text: String; var header: Bool; var align: String }
            var rows: [[Cell]] = []
            while index < lines.count, isTableLine(lines[index]) {
                var line = lines[index].trimmingCharacters(in: .whitespaces)
                if let m = Pattern.rowAttributes.firstMatch(in: line, range: line.fullRange) {
                    line = line.substring(from: NSMaxRange(m.range) - 1)
                }
                if line.hasPrefix("|") { line.removeFirst() }
                if line.hasSuffix("|") { line.removeLast() }
                let cells = line.components(separatedBy: "|").map { raw -> Cell in
                    var text = raw
                    var header = false
                    var align = ""
                    if let m = Pattern.cellAttributes.firstMatch(in: raw, range: raw.fullRange) {
                        let attrs = raw.substring(m.range(at: 1))
                        header = attrs.contains("_")
                        if attrs.contains("<>") { align = "" }
                        else if attrs.contains("=") { align = "center" }
                        else if attrs.contains(">") { align = "right" }
                        else if attrs.contains("<") { align = "left" }
                        text = raw.substring(from: NSMaxRange(m.range))
                    }
                    return Cell(text: inline(text.trimmingCharacters(in: .whitespaces)), header: header, align: align)
                }
                rows.append(cells)
                index += 1
            }
            guard !rows.isEmpty else { return "" }
            let columns = rows.map(\.count).max() ?? 0
            let padded = rows.map { row in row + Array(repeating: Cell(text: "", header: false, align: ""), count: columns - row.count) }
            let header = padded[0]
            let body = Array(padded.dropFirst())
            let aligns = (0..<columns).map { col -> String in
                let a = header[col].align
                return a.isEmpty ? (body.first(where: { !$0[col].align.isEmpty })?[col].align ?? "") : a
            }
            let widths = (0..<columns).map { col in
                max(3, padded.map { $0[col].text.count }.max() ?? 3)
            }
            func row(_ cells: [Cell]) -> String {
                "| " + cells.enumerated().map { i, c in c.text.padded(toWidth: widths[i]) }
                    .joined(separator: " | ") + " |"
            }
            let separator = "| " + (0..<columns).map { col -> String in
                let w = widths[col]
                switch aligns[col] {
                case "center": return ":" + String(repeating: "-", count: w - 2) + ":"
                case "right": return String(repeating: "-", count: w - 1) + ":"
                case "left": return ":" + String(repeating: "-", count: w - 1)
                default: return String(repeating: "-", count: w)
                }
            }.joined(separator: " | ") + " |"
            return ([row(header), separator] + body.map(row)).joined(separator: "\n")
        }

        // MARK: - Inline

        /// Geschützte Teile, die bis zum Schluss nicht weiter verarbeitet werden. Eine Liste
        /// für einen Inline-Aufruf samt aller verschachtelten Aufrufe (Linkbeschriftungen).
        final class Placeholders {
            private var values: [String] = []

            func protect(_ value: String) -> String {
                values.append(value)
                return "\u{E000}\(values.count - 1)\u{E001}"
            }

            /// Setzt die Teile ein (auch verschachtelte). Nur selbst vergebene Nummern zählen.
            func restore(_ text: String) -> String {
                var s = text
                var remaining = 100_000
                while remaining > 0, let range = s.range(of: "\u{E000}[0-9]+\u{E001}", options: .regularExpression) {
                    remaining -= 1
                    let number = Int(s[range].dropFirst().dropLast()) ?? -1
                    s.replaceSubrange(range, with: values.indices.contains(number) ? values[number] : "")
                }
                return s
            }
        }

        func inline(_ text: String) -> String {
            let placeholders = Placeholders()
            return placeholders.restore(inline(text, placeholders))
        }

        /// Inline-Formatierung ohne Auflösen der Platzhalter.
        func inline(_ text: String, _ placeholders: Placeholders) -> String {
            var s = text
            func protect(_ value: String) -> String { placeholders.protect(value) }

            // ==notextile== und @code@ unverändert lassen.
            s = Pattern.notextileInline.replace(in: s) { m, str in protect(str.substring(m.range(at: 1))) }
            s = Pattern.code.replace(in: s) { m, str in
                let code = decodeEntities(str.substring(m.range(at: 1)))
                let fence = code.contains("`") ? "``" : "`"
                let pad = code.hasPrefix("`") || code.hasSuffix("`") ? " " : ""
                return protect(fence + pad + code + pad + fence)
            }

            // Bilder (vor Links, da !bild!:url)
            s = Pattern.image.replace(in: s) { m, str in
                let url = str.substring(m.range(at: 1))
                let alt = m.range(at: 2).location != NSNotFound ? str.substring(m.range(at: 2)) : ""
                var md = "![\(alt)](\(url))"
                if m.range(at: 3).location != NSNotFound {
                    md = "[\(md)](\(self.resolve(str.substring(m.range(at: 3)))))"
                }
                return protect(md)
            }

            // Links "Text(Titel)":url, auch [["…":url]]
            s = Pattern.link.replace(in: s) { m, str in
                var label = str.substring(m.range(at: 1))
                var title = ""
                if let t = Pattern.linkTitle.firstMatch(in: label, range: label.fullRange) {
                    title = label.substring(t.range(at: 1))
                    label = label.substring(with: NSRange(location: 0, length: t.range.location))
                }
                let url = self.resolve(str.substring(m.range(at: 2)))
                let titlePart = title.isEmpty ? "" : " \"\(title)\""
                return protect("[\(self.inline(label.trimmingCharacters(in: .whitespaces), placeholders))](\(url)\(titlePart))")
            }

            // Fußnotenverweise
            s = Pattern.footnoteRef.replace(in: s) { m, str in "[^" + str.substring(m.range(at: 1)) + "]" }

            // Spans: Ergebnis schützen, damit erzeugtes Markdown (z. B. *kursiv*) nicht von
            // einer späteren Regel erneut als Textile gelesen wird; Inhalt rekursiv behandeln.
            func applySpans(_ input: String) -> String {
                var x = Pattern.bracketSpan.replace(in: input) { m, str in
                    protect(self.span(marker: str.substring(m.range(at: 1)), content: applySpans(str.substring(m.range(at: 2)))))
                }
                for pattern in Pattern.spans {
                    x = pattern.regex.replace(in: x) { m, str in
                        protect(self.span(marker: pattern.marker, content: applySpans(str.substring(m.range(at: 1)))))
                    }
                }
                return x
            }
            s = applySpans(s)

            // Typografische Zeichen
            s = s.replacingOccurrences(of: "(c)", with: "©", options: .caseInsensitive)
                .replacingOccurrences(of: "(r)", with: "®", options: .caseInsensitive)
                .replacingOccurrences(of: "(tm)", with: "™", options: .caseInsensitive)
                .replacingOccurrences(of: " -- ", with: " – ")
            return s
        }

        func span(marker: String, content: String) -> String {
            let inner = Pattern.spanAttributes.replace(in: content) { _, _ in "" }
            switch marker {
            case "*", "**": return "**\(inner)**"
            case "_", "__", "??": return "*\(inner)*"
            case "-": return "~~\(inner)~~"
            case "+": return "<ins>\(inner)</ins>"
            case "^": return "<sup>\(inner)</sup>"
            case "~": return "<sub>\(inner)</sub>"
            case "%": return inner
            case "@": return "`\(inner)`"
            default: return inner
            }
        }

        func resolve(_ url: String) -> String {
            aliases[url] ?? url
        }

        func fenced(_ code: String, language: String) -> String {
            var fence = "```"
            while code.contains(fence) { fence += "`" }
            return fence + language + "\n" + code + "\n" + fence
        }

        func decodeEntities(_ s: String) -> String {
            s.replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&#39;", with: "'")
                .replacingOccurrences(of: "&amp;", with: "&")
        }
    }

    // MARK: - Muster

    private enum Pattern {
        static func make(_ p: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
            try! NSRegularExpression(pattern: p, options: options)
        }

        /// Attribute: (klasse#id) {stil} [sprache] und Ausrichtung/Einrückung < > = ( )
        static let attrs = #"(?:\([^)\s][^)]*\)|\{[^}]*\}|\[[^\]]*\]|<>|[<>=]|\(+|\)+)*"#

        static let blockSignature = make(#"^(h[1-6]|p|bq|bc|pre|fn\d+|notextile|table|###)("# + attrs + #")(\.\.?)(?:\s+|$)"#)
        static let classAttribute = make(#"\(([^)]+)\)"#)
        static let alias = make(#"^\[([^\]\s]+)\]((?:https?|ftp|mailto):\S+|/\S*)\s*$"#)
        static let listItem = make(#"^([*#]+)"# + attrs + #"\s+"#)
        static let tableRow = make(#"^\s*(?:"# + attrs + #"\.\s*)?\|.*\|\s*$"#)
        static let rowAttributes = make(#"^(?:\([^)]*\)|\{[^}]*\}|\[[^\]]*\]|[<>=^~])+\.\s*\|"#)
        static let cellAttributes = make(#"^\s*((?:_|<>|[<>=^~]|\\\d+|/\d+|\{[^}]*\}|\([^)]*\)|\[[^\]]*\])+)\.\s"#)
        static let preCodeOpen = make(#"^\s*<pre[^>]*>\s*<code(?:\s+class\s*=\s*["']?(?:language-)?([\w+#.-]+)["']?)?[^>]*>"#, [.caseInsensitive])
        static let preOpen = make(#"^\s*<pre[^>]*>"#, [.caseInsensitive])

        static let notextileInline = make(#"==(.+?)=="#)
        static let code = make(#"(?<![\w@])@(?=\S)(.+?)(?<=\S)@(?![\w@])"#)
        static let image = make(#"!(?:<>|[<>=]|\([^)\s][^)]*\)|\{[^}]*\})*([^\s(!]+)\s*(?:\(([^)]*)\))?!(?::([^\s<>"]+[^\s<>".,;:!?)\]]))?"#)
        static let link = make(#"\[?"([^"]+)":((?:[a-zA-Z][a-zA-Z0-9+.-]*:|/|#|\.{0,2}/)?[^\s<>"\]]*[^\s<>".,;:!?)\]])\]?"#)
        static let linkTitle = make(#"\(([^)]+)\)\s*$"#)
        static let footnoteRef = make(#"(?<=[\w.,;:!?)'"])\[(\d+)\](?![(:])"#)
        static let bracketSpan = make(#"\[(\*\*|__|\?\?|[*_\-+^~%])(?=\S)(.+?)(?<=\S)\1\]"#)
        static let spanAttributes = make(#"^(?:\([^)]*\)|\{[^}]*\}|\[[^\]]*\])+"#)

        static let spans: [(marker: String, regex: NSRegularExpression)] = [
            "**", "__", "??", "*", "_", "-", "+", "^", "~", "%",
        ].map { marker in
            let m = NSRegularExpression.escapedPattern(for: marker)
            let before = #"(?<![^\s(\[{>"'\x{E001}])"#
            let after = #"(?=$|[\s.,;:!?)\]}<"'\-\x{E000}])"#
            return (marker, make(before + m + #"(?=[^\s"# + m + #"])(.+?)(?<=[^\s])"# + m + after))
        }
    }
}

// MARK: - Hilfen

extension String {
    var fullRange: NSRange { NSRange(location: 0, length: (self as NSString).length) }
    func substring(_ range: NSRange) -> String { (self as NSString).substring(with: range) }
    func substring(with range: NSRange) -> String { (self as NSString).substring(with: range) }
    func substring(from location: Int) -> String { (self as NSString).substring(from: location) }

    /// Hängt Leerzeichen an, bis `width` Zeichen erreicht sind. Kürzt nie – anders als
    /// `padding(toLength:)`, das in UTF-16-Einheiten zählt und Emoji-Text abschneidet.
    func padded(toWidth width: Int) -> String {
        self + String(repeating: " ", count: Swift.max(0, width - count))
    }
}

extension NSRegularExpression {
    /// Ersetzt alle Treffer durch das Ergebnis von `transform` (von hinten nach vorn).
    func replace(in string: String, _ transform: (NSTextCheckingResult, String) -> String) -> String {
        let matches = self.matches(in: string, range: string.fullRange)
        guard !matches.isEmpty else { return string }
        let result = NSMutableString(string: string)
        for m in matches.reversed() {
            result.replaceCharacters(in: m.range, with: transform(m, string))
        }
        return result as String
    }
}
