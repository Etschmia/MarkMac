import Foundation

/// Eine Textänderung: ersetze `range` durch `replacement`, danach Auswahl `selection`.
public struct TextEdit: Equatable, Sendable {
    public var range: NSRange
    public var replacement: String
    public var selection: NSRange

    public init(range: NSRange, replacement: String, selection: NSRange) {
        self.range = range
        self.replacement = replacement
        self.selection = selection
    }

    /// Wendet die Änderung auf einen String an (für Tests und Vorschau).
    public func applied(to text: String) -> String {
        (text as NSString).replacingCharacters(in: range, with: replacement)
    }
}

/// Markdown-Formatierungen der Symbolleiste. Reine Funktionen: Text + Auswahl rein,
/// `TextEdit` raus. Wirken auf die Auswahl oder fügen an der Cursorposition ein.
public enum MarkdownFormatter {
    public enum InlineStyle: Sendable {
        case bold, italic, strikethrough, code

        var marker: String {
            switch self {
            case .bold: "**"
            case .italic: "*"
            case .strikethrough: "~~"
            case .code: "`"
            }
        }
    }

    public enum LineStyle: Sendable {
        case quote, bullet, numbered, task
    }

    // MARK: - Inline

    public static func toggleInline(_ style: InlineStyle, in text: NSString, selection: NSRange) -> TextEdit {
        let m = style.marker
        let ml = (m as NSString).length
        var sel = selection

        if style == .code, sel.length > 0, text.substring(with: sel).contains("\n") {
            return codeBlock(in: text, selection: selection)
        }

        if sel.length == 0 {
            let word = wordRange(in: text, at: sel.location)
            if word.length > 0 {
                sel = word
            } else {
                return TextEdit(range: sel, replacement: m + m, selection: NSRange(location: sel.location + ml, length: 0))
            }
        }
        sel = trimmedWhitespace(in: text, sel)
        if sel.length == 0 { sel = selection }

        // Fall A: Marker stehen um die Auswahl herum → entfernen.
        if sel.location >= ml, NSMaxRange(sel) + ml <= text.length,
           text.substring(with: NSRange(location: sel.location - ml, length: ml)) == m,
           text.substring(with: NSRange(location: NSMaxRange(sel), length: ml)) == m,
           !isPartOfLongerStar(style, text, before: sel.location - ml, after: NSMaxRange(sel) + ml) {
            let inner = text.substring(with: sel)
            return TextEdit(
                range: NSRange(location: sel.location - ml, length: sel.length + 2 * ml),
                replacement: inner,
                selection: NSRange(location: sel.location - ml, length: sel.length)
            )
        }

        // Fall B: Auswahl enthält die Marker selbst → entfernen.
        let selected = text.substring(with: sel)
        if sel.length >= 2 * ml, selected.hasPrefix(m), selected.hasSuffix(m),
           !(style == .italic && selected.hasPrefix("**") && !selected.hasPrefix("***")) {
            let inner = (selected as NSString).substring(with: NSRange(location: ml, length: sel.length - 2 * ml))
            return TextEdit(range: sel, replacement: inner, selection: NSRange(location: sel.location, length: (inner as NSString).length))
        }

        // Sonst: einfassen.
        return TextEdit(
            range: sel,
            replacement: m + selected + m,
            selection: NSRange(location: sel.location + ml, length: sel.length)
        )
    }

    /// Kursiv (`*`) soll fett (`**`) nicht halbieren: `**x**` gilt nicht als kursiv.
    private static func isPartOfLongerStar(_ style: InlineStyle, _ text: NSString, before: Int, after: Int) -> Bool {
        guard style == .italic else { return false }
        let starBefore = before > 0 && text.character(at: before - 1) == 0x2A
        let starAfter = after < text.length && text.character(at: after) == 0x2A
        guard starBefore && starAfter else { return false }
        // ***x*** ist fett+kursiv: kursiv darf entfernt werden.
        let tripleBefore = before > 1 && text.character(at: before - 2) == 0x2A
        let tripleAfter = after + 1 < text.length && text.character(at: after + 1) == 0x2A
        return !(tripleBefore && tripleAfter)
    }

    // MARK: - Überschriften

    /// Setzt Überschriftsebene 1…6 für alle betroffenen Zeilen; 0 = normaler Text.
    /// Ist die Ebene schon gesetzt, wird sie entfernt.
    public static func setHeading(_ level: Int, in text: NSString, selection: NSRange) -> TextEdit {
        let block = lineBlock(in: text, selection: selection)
        let lines = block.lines
        let existing = lines.filter { !$0.isBlank }.map { headingLevel($0) }
        let target = (level > 0 && !existing.isEmpty && existing.allSatisfy { $0 == level }) ? 0 : level
        let newLines = lines.map { line -> String in
            if line.isBlank && lines.count > 1 { return line }
            let body = stripHeading(line)
            return target == 0 ? body : String(repeating: "#", count: target) + " " + body
        }
        return blockEdit(block, newLines: newLines, original: selection, text: text)
    }

    static func headingLevel(_ line: String) -> Int {
        let trimmed = line.drop(while: { $0 == " " })
        let hashes = trimmed.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(hashes) else { return 0 }
        let rest = trimmed.dropFirst(hashes)
        return rest.isEmpty || rest.first == " " || rest.first == "\t" ? hashes : 0
    }

    private static func stripHeading(_ line: String) -> String {
        guard headingLevel(line) > 0 else { return line }
        let trimmed = line.drop(while: { $0 == " " })
        return String(trimmed.drop(while: { $0 == "#" }).drop(while: { $0 == " " || $0 == "\t" }))
    }

    // MARK: - Zeilenpräfixe (Zitat, Listen)

    public static func toggleLineStyle(_ style: LineStyle, in text: NSString, selection: NSRange) -> TextEdit {
        let block = lineBlock(in: text, selection: selection)
        let lines = block.lines
        let content = lines.filter { !$0.isBlank }
        let newLines: [String]

        switch style {
        case .quote:
            let allQuoted = !content.isEmpty && content.allSatisfy { $0.drop(while: { $0 == " " }).hasPrefix(">") }
            if allQuoted {
                newLines = lines.map { line in
                    let indent = line.prefix(while: { $0 == " " })
                    var rest = line.dropFirst(indent.count)
                    if rest.hasPrefix(">") { rest = rest.dropFirst() }
                    if rest.hasPrefix(" ") { rest = rest.dropFirst() }
                    return String(indent) + String(rest)
                }
            } else {
                newLines = lines.map { $0.isBlank ? ">" : "> " + $0 }
            }
        case .bullet, .numbered, .task:
            let allSame = !content.isEmpty && content.allSatisfy { listKind($0) == style }
            var number = 0
            newLines = lines.map { line in
                if line.isBlank && lines.count > 1 { return line }
                let (indent, body) = stripListMarker(line)
                if allSame { return indent + body }
                number += 1
                switch style {
                case .bullet: return indent + "- " + body
                case .numbered: return indent + "\(number). " + body
                case .task: return indent + "- [ ] " + body
                case .quote: return line
                }
            }
        }
        return blockEdit(block, newLines: newLines, original: selection, text: text)
    }

    private static let listPattern = try! NSRegularExpression(pattern: #"^([ \t]*)(?:([-*+])[ \t]+(\[[ xX]\][ \t]+)?|(\d{1,9})[.)][ \t]+)"#)

    static func listKind(_ line: String) -> LineStyle? {
        let ns = line as NSString
        guard let m = listPattern.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        if m.range(at: 4).location != NSNotFound { return .numbered }
        if m.range(at: 3).location != NSNotFound { return .task }
        return .bullet
    }

    private static func stripListMarker(_ line: String) -> (indent: String, body: String) {
        let ns = line as NSString
        if let m = listPattern.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
            return (ns.substring(with: m.range(at: 1)), ns.substring(from: NSMaxRange(m.range)))
        }
        let indent = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
        return (indent, String(line.dropFirst(indent.count)))
    }

    // MARK: - Blöcke

    public static func codeBlock(in text: NSString, selection: NSRange) -> TextEdit {
        let block = lineBlock(in: text, selection: selection)
        let lines = block.lines
        // Schon ein Codeblock? Dann Zäune entfernen.
        if lines.count >= 2, lines.first!.hasPrefix("```"), lines.last!.trimmingCharacters(in: .whitespaces) == "```" {
            let inner = Array(lines.dropFirst().dropLast())
            return blockEdit(block, newLines: inner, original: nil, text: text)
        }
        if lines.allSatisfy(\.isBlank) {
            let replacement = "```\n\n```"
            return TextEdit(range: block.contentRange, replacement: replacement,
                            selection: NSRange(location: block.contentRange.location + 4, length: 0))
        }
        let newLines = ["```"] + lines + ["```"]
        let edit = blockEdit(block, newLines: newLines, original: nil, text: text)
        // Cursor hinter die öffnenden Backticks, um die Sprache einzugeben.
        return TextEdit(range: edit.range, replacement: edit.replacement,
                        selection: NSRange(location: block.contentRange.location + 3, length: 0))
    }

    public static func link(in text: NSString, selection: NSRange, url: String?, image: Bool = false) -> TextEdit {
        let prefix = image ? "![" : "["
        let pl = (prefix as NSString).length
        let selected = selection.length > 0 ? text.substring(with: selection) : ""
        if !selected.isEmpty, !selected.contains("\n"), looksLikeURL(selected) {
            let replacement = prefix + "](" + selected + ")"
            return TextEdit(range: selection, replacement: replacement, selection: NSRange(location: selection.location + pl, length: 0))
        }
        let target = url ?? "https://"
        if selected.isEmpty {
            let replacement = prefix + "](" + target + ")"
            return TextEdit(range: selection, replacement: replacement, selection: NSRange(location: selection.location + pl, length: 0))
        }
        let replacement = prefix + selected + "](" + target + ")"
        let urlStart = selection.location + pl + (selected as NSString).length + 2
        // Ohne bekannte Adresse den Platzhalter auswählen, damit Einsetzen ihn ersetzt.
        let newSelection = url == nil
            ? NSRange(location: urlStart, length: (target as NSString).length)
            : NSRange(location: urlStart + (target as NSString).length + 1, length: 0)
        return TextEdit(range: selection, replacement: replacement, selection: newSelection)
    }

    public static func looksLikeURL(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard !t.contains(" ") else { return false }
        return t.hasPrefix("http://") || t.hasPrefix("https://") || t.hasPrefix("mailto:") || t.hasPrefix("www.")
    }

    public static func table(in text: NSString, selection: NSRange) -> TextEdit {
        let template = """
        | Spalte 1 | Spalte 2 | Spalte 3 |
        | -------- | -------- | -------- |
        |          |          |          |
        |          |          |          |
        """
        let edit = insertBlock(template, in: text, at: selection)
        let start = edit.range.location + (edit.replacement as NSString).range(of: "Spalte 1").location
        return TextEdit(range: edit.range, replacement: edit.replacement, selection: NSRange(location: start, length: 8))
    }

    public static func horizontalRule(in text: NSString, selection: NSRange) -> TextEdit {
        let edit = insertBlock("---", in: text, at: selection)
        let end = edit.range.location + (edit.replacement as NSString).length
        return TextEdit(range: edit.range, replacement: edit.replacement, selection: NSRange(location: end, length: 0))
    }

    /// Fügt einen Block als eigenen Absatz ein (mit Leerzeilen davor und danach, wo nötig).
    private static func insertBlock(_ block: String, in text: NSString, at selection: NSRange) -> TextEdit {
        let line = text.lineRange(for: NSRange(location: min(selection.location, text.length), length: 0))
        let lineText = text.substring(with: line).trimmingCharacters(in: .newlines)
        if lineText.trimmingCharacters(in: .whitespaces).isEmpty {
            // Leere Zeile: hier einfügen. Leerzeile davor, falls die Zeile davor Text hat.
            let previousBlank = line.location == 0 || isBlankLine(before: line.location, in: text)
            let lead = previousBlank ? "" : "\n"
            let hasNewline = NSMaxRange(line) > line.location && text.character(at: NSMaxRange(line) - 1) == 0x0A
            let nextBlank = NSMaxRange(line) >= text.length || isBlankLine(at: NSMaxRange(line), in: text)
            let trail = hasNewline ? (nextBlank ? "\n" : "\n\n") : "\n"
            return TextEdit(range: NSRange(location: line.location, length: line.length),
                            replacement: lead + block + trail,
                            selection: NSRange(location: line.location + (lead as NSString).length, length: 0))
        }
        // Zeile mit Text: als neuen Absatz dahinter.
        let end = NSMaxRange(line)
        let endsWithNewline = end > 0 && text.character(at: end - 1) == 0x0A
        let insertAt = endsWithNewline ? end - 1 : end
        let replacement: String
        if endsWithNewline {
            // Der vorhandene Zeilenumbruch folgt dem Block; ggf. noch eine Leerzeile davor.
            replacement = "\n\n" + block + (isBlankLine(at: end, in: text) ? "" : "\n")
        } else {
            replacement = "\n\n" + block + "\n"
        }
        return TextEdit(range: NSRange(location: insertAt, length: 0), replacement: replacement,
                        selection: NSRange(location: insertAt + 2, length: 0))
    }

    private static func isBlankLine(before location: Int, in text: NSString) -> Bool {
        guard location > 0 else { return true }
        let previous = text.lineRange(for: NSRange(location: location - 1, length: 0))
        return text.substring(with: previous).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func isBlankLine(at location: Int, in text: NSString) -> Bool {
        guard location < text.length else { return true }
        let line = text.lineRange(for: NSRange(location: location, length: 0))
        return text.substring(with: line).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Hilfsfunktionen

    struct LineBlock {
        /// Ganze Zeilen ohne den letzten Zeilenumbruch.
        var contentRange: NSRange
        var lines: [String]
    }

    static func lineBlock(in text: NSString, selection: NSRange) -> LineBlock {
        var sel = selection
        // Endet die Auswahl direkt am Anfang einer Zeile, gehört diese Zeile nicht dazu.
        if sel.length > 0, NSMaxRange(sel) <= text.length, NSMaxRange(sel) > 0,
           text.character(at: NSMaxRange(sel) - 1) == 0x0A {
            sel.length -= 1
        }
        let range = text.lineRange(for: sel)
        var content = range
        if content.length > 0, text.character(at: NSMaxRange(content) - 1) == 0x0A { content.length -= 1 }
        if content.length > 0, text.character(at: NSMaxRange(content) - 1) == 0x0D { content.length -= 1 }
        let lines = text.substring(with: content).components(separatedBy: "\n")
        return LineBlock(contentRange: content, lines: lines)
    }

    private static func blockEdit(_ block: LineBlock, newLines: [String], original: NSRange?, text: NSString) -> TextEdit {
        let replacement = newLines.joined(separator: "\n")
        let newLength = (replacement as NSString).length
        var selection = NSRange(location: block.contentRange.location, length: newLength)
        if let original, original.length == 0, block.lines.count == 1, newLines.count == 1 {
            // Eine Zeile: Cursor relativ zum Textende der Zeile erhalten.
            let oldEnd = NSMaxRange(block.contentRange)
            let fromEnd = max(0, oldEnd - NSMaxRange(original))
            let newEnd = block.contentRange.location + newLength
            selection = NSRange(location: max(block.contentRange.location, newEnd - fromEnd), length: 0)
        }
        return TextEdit(range: block.contentRange, replacement: replacement, selection: selection)
    }

    static func wordRange(in text: NSString, at location: Int) -> NSRange {
        func isWord(_ c: unichar) -> Bool {
            guard let scalar = Unicode.Scalar(c) else { return true } // Surrogate: Teil eines Wortes
            return CharacterSet.alphanumerics.contains(scalar) || c == 0x5F
        }
        var start = location
        var end = location
        while start > 0, isWord(text.character(at: start - 1)) { start -= 1 }
        while end < text.length, isWord(text.character(at: end)) { end += 1 }
        return NSRange(location: start, length: end - start)
    }

    private static func trimmedWhitespace(in text: NSString, _ range: NSRange) -> NSRange {
        var start = range.location
        var end = NSMaxRange(range)
        func isSpace(_ c: unichar) -> Bool { c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D }
        while start < end, isSpace(text.character(at: start)) { start += 1 }
        while end > start, isSpace(text.character(at: end - 1)) { end -= 1 }
        return NSRange(location: start, length: end - start)
    }
}

private extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespaces).isEmpty }
}
