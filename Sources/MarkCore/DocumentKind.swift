import Foundation

/// Was eine geöffnete Datei enthält. Danach richten sich Hervorhebung, Vorschau und Export.
public enum DocumentKind: Equatable, Sendable {
    case markdown
    /// Einfacher Text ohne erkennbare Auszeichnung.
    case plain
    case code(CodeLanguage)

    public static let markdownExtensions: Set<String> = [
        "md", "markdown", "mdown", "mkd", "mkdn", "mdwn", "mdx", "rmd", "qmd",
    ]

    public static func isMarkdownFile(_ fileName: String) -> Bool {
        markdownExtensions.contains((fileName as NSString).pathExtension.lowercased())
    }

    /// Endung bzw. Dateiname entscheiden zuerst, dann der Inhalt (Shebang, XML, JSON, Markdown).
    public static func detect(fileName: String, text: String) -> DocumentKind {
        if isMarkdownFile(fileName) { return .markdown }
        if let language = CodeLanguage.named(forFile: fileName) ?? CodeLanguage.detected(in: text) {
            return .code(language)
        }
        return looksLikeMarkdown(text) ? .markdown : .plain
    }

    /// Schätzt, ob ein Text Markdown enthält. Einzelne Zeichen, die auch in gewöhnlichen Texten
    /// vorkommen (Spiegelstriche, eine Zeile mit `#`), reichen nicht.
    public static func looksLikeMarkdown(_ text: String) -> Bool {
        let sample = String(text.prefix(100_000))
        var lines = sample.components(separatedBy: .newlines)
        // Windows-Zeilenenden liefern zwischen CR und LF eine Leerzeile.
        if sample.contains("\r\n") { lines = sample.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") }

        var score = 0
        var headings = 0, bullets = 0, quotes = 0, fences = 0
        var strong = false
        var previousBlank = true
        for (index, line) in lines.enumerated() {
            let ns = line as NSString
            let full = NSRange(location: 0, length: ns.length)
            func has(_ regex: NSRegularExpression) -> Bool { regex.firstMatch(in: line, range: full) != nil }

            if has(Pattern.fence) { fences += 1; previousBlank = false; continue }
            if fences % 2 == 1 { continue }
            let blank = line.allSatisfy(\.isWhitespace)
            if !blank {
                if has(Pattern.heading) {
                    // `# Kommentar` direkt über einer Einstellung ist keine Überschrift.
                    let nextBlank = index + 1 >= lines.count || lines[index + 1].allSatisfy(\.isWhitespace)
                    if line.hasPrefix("##") { headings += 1 }
                    if previousBlank && nextBlank { headings += 1 }
                }
                if has(Pattern.taskItem) || containsLink(line) || has(Pattern.tableDelimiter) { strong = true }
                if has(Pattern.bullet) { bullets += 1 }
                if has(Pattern.quote) { quotes += 1 }
                if has(Pattern.bold) { score += 1 }
                if has(Pattern.codeSpan) { score += 1 }
            }
            previousBlank = blank
        }
        if strong || fences >= 2 { return true }
        score = min(score, 3) + min(headings, 3) + (bullets >= 2 ? 1 : 0) + (quotes > 0 ? 1 : 0)
        return score >= 3
    }

    /// `[Text](ziel)` bzw. `[Text](ziel "Titel")`, wobei das Ziel wie eine Adresse oder ein Pfad
    /// aussieht. Von Hand statt als regulärer Ausdruck: Der liefe bei vielen offenen Klammern
    /// ab jeder bis zum Zeilenende.
    static func containsLink(_ line: String) -> Bool {
        let s = Array(line.utf16)
        let n = s.count
        func ch(_ c: Character) -> UInt16 { c.utf16.first! }
        func isSpace(_ c: UInt16) -> Bool { c == 0x20 || (c >= 0x09 && c <= 0x0D) }
        func isName(_ c: UInt16) -> Bool {
            (c >= 0x30 && c <= 0x39) || ((c | 0x20) >= 0x61 && (c | 0x20) <= 0x7A) || c == ch("_") || c == ch("-") || c >= 0x80
        }
        /// Ende des zuletzt durchsuchten Ziels; weiter vorn beginnende Ziele enden an derselben Stelle.
        var targetEnd = 0
        var open: Int?
        for k in 0..<n {
            if s[k] == ch("[") { open = open ?? k; continue }
            guard s[k] == ch("]") else { continue }
            defer { open = nil }
            guard let start = open, k - start > 1, k + 1 < n, s[k + 1] == ch("(") else { continue }
            let target = k + 2
            if targetEnd < target {
                targetEnd = target
                while targetEnd < n, s[targetEnd] != ch(")"), !isSpace(s[targetEnd]) { targetEnd += 1 }
            }
            guard targetEnd < n else { continue }
            var end = targetEnd
            if s[end] != ch(")") {
                guard end + 1 < n, s[end] == ch(" "), s[end + 1] == ch("\""),
                      let quote = s[(end + 2)...].firstIndex(of: ch("\"")) else { continue }
                end = quote + 1
                guard end < n, s[end] == ch(")") else { continue }
            }
            let prefix = String(decoding: s[target..<min(targetEnd, target + 8)], as: UTF16.self)
            if ["http://", "https://", "mailto:", ".", "/", "#"].contains(where: prefix.hasPrefix) { return true }
            let name = s[target..<targetEnd].prefix(while: isName)
            if !name.isEmpty, name.endIndex < targetEnd, s[name.endIndex] == ch(".") || s[name.endIndex] == ch("/") { return true }
        }
        return false
    }

    private enum Pattern {
        static func make(_ pattern: String) -> NSRegularExpression {
            // swiftlint:disable:next force_try
            try! NSRegularExpression(pattern: pattern)
        }
        static let fence = make(#"^ {0,3}(?:`{3,}[^`]*|~{3,}.*)$"#)
        static let heading = make(#"^#{1,6}[ \t]+\S"#)
        static let taskItem = make(#"^[ \t]*[-*+] \[[ xX]\] \S"#)
        static let tableDelimiter = make(#"^ {0,3}\|[ \t]*:?-{2,}:?[ \t]*(?:\|[ \t]*:?-{2,}:?[ \t]*)*\|[ \t]*$"#)
        static let bullet = make(#"^[ \t]*(?:[-*+]|\d{1,3}\.)[ \t]+\S"#)
        static let quote = make(#"^ {0,3}>[ \t]?\S"#)
        static let bold = make(#"(?<![\w*])\*\*(?=\S)[^*\n]+(?<=\S)\*\*(?![\w*])"#)
        static let codeSpan = make(#"(?<!`)`[^`\n]+`(?!`)"#)
    }
}
