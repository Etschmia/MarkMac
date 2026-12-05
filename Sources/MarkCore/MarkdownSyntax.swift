import Foundation

/// Leichtgewichtiger Tokenizer für die Syntaxhervorhebung im Editor.
/// Arbeitet zeilenweise auf UTF-16-Bereichen (NSRange), damit das Ergebnis direkt auf
/// `NSTextStorage` angewendet werden kann. Bewusst kein vollständiger Parser: schnell,
/// fehlertolerant, gut genug für dezente Farben.
public enum MarkdownSyntax {
    public enum Kind: Equatable, Hashable, Sendable {
        case heading(Int)
        case marker            // # * _ ~~ ` > - 1. | usw.
        case emphasis
        case strong
        case strikethrough
        case codeSpan
        case codeBlock
        case codeFence
        case blockquote
        case listMarker
        case taskBox
        case horizontalRule
        case linkText
        case linkURL
        case footnote
        case html
        case tableDelimiter
    }

    public struct Token: Equatable, Sendable {
        public var kind: Kind
        public var range: NSRange
        public init(_ kind: Kind, _ range: NSRange) {
            self.kind = kind
            self.range = range
        }
    }

    struct Fence {
        var character: unichar
        var length: Int
    }

    // MARK: - Öffentliche API

    /// Tokens für alle Zeilen, die `range` berührt. Der Zustand von Codeblöcken davor wird
    /// berücksichtigt.
    public static func tokens(in text: NSString, range: NSRange) -> [Token] {
        let lines = text.lineRange(for: NSRange(location: min(range.location, text.length), length: min(range.length, text.length - min(range.location, text.length))))
        var fence = fenceState(in: text, before: lines.location)
        var tokens: [Token] = []
        var location = lines.location
        let end = NSMaxRange(lines)
        while location < end || (location == end && location == lines.location) {
            let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
            tokenizeLine(text, lineRange, fence: &fence, into: &tokens)
            if NSMaxRange(lineRange) <= location { break }
            location = NSMaxRange(lineRange)
        }
        return tokens
    }

    /// Anzahl der Zeilen, die einen Codeblock öffnen oder schließen könnten. Ändert sie sich
    /// durch eine Bearbeitung, muss das ganze Dokument neu eingefärbt werden.
    public static func fenceLineCount(in text: NSString) -> Int {
        var count = 0
        var location = 0
        while location < text.length {
            let line = text.lineRange(for: NSRange(location: location, length: 0))
            if fenceOpening(text, line) != nil { count += 1 }
            location = NSMaxRange(line)
        }
        return count
    }

    // MARK: - Zeilenweise

    static func fenceState(in text: NSString, before offset: Int) -> Fence? {
        var fence: Fence?
        var location = 0
        while location < offset {
            let line = text.lineRange(for: NSRange(location: location, length: 0))
            if let open = fence {
                if isClosingFence(text, line, open) { fence = nil }
            } else if let opening = fenceOpening(text, line) {
                fence = opening
            }
            location = NSMaxRange(line)
        }
        return fence
    }

    /// Ohne Zeilenumbruch am Ende.
    private static func content(_ text: NSString, _ line: NSRange) -> NSRange {
        var length = line.length
        while length > 0 {
            let c = text.character(at: line.location + length - 1)
            if c == 0x0A || c == 0x0D { length -= 1 } else { break }
        }
        return NSRange(location: line.location, length: length)
    }

    private static func leadingSpaces(_ text: NSString, _ r: NSRange) -> Int {
        var n = 0
        while n < r.length, text.character(at: r.location + n) == 0x20 { n += 1 }
        return n
    }

    static func fenceOpening(_ text: NSString, _ line: NSRange) -> Fence? {
        let r = content(text, line)
        let indent = leadingSpaces(text, r)
        guard indent <= 3, indent < r.length else { return nil }
        let c = text.character(at: r.location + indent)
        guard c == 0x60 || c == 0x7E else { return nil } // ` oder ~
        var n = 0
        while indent + n < r.length, text.character(at: r.location + indent + n) == c { n += 1 }
        guard n >= 3 else { return nil }
        if c == 0x60 {
            // Backtick-Fences dürfen in der Info-Zeile keine Backticks enthalten.
            let rest = NSRange(location: r.location + indent + n, length: r.length - indent - n)
            if text.range(of: "`", options: [], range: rest).location != NSNotFound { return nil }
        }
        return Fence(character: c, length: n)
    }

    private static func isClosingFence(_ text: NSString, _ line: NSRange, _ open: Fence) -> Bool {
        let r = content(text, line)
        let indent = leadingSpaces(text, r)
        guard indent <= 3 else { return false }
        var n = 0
        while indent + n < r.length, text.character(at: r.location + indent + n) == open.character { n += 1 }
        guard n >= open.length else { return false }
        for i in (indent + n)..<r.length where text.character(at: r.location + i) != 0x20 && text.character(at: r.location + i) != 0x09 {
            return false
        }
        return true
    }

    private static func tokenizeLine(_ text: NSString, _ line: NSRange, fence: inout Fence?, into tokens: inout [Token]) {
        let r = content(text, line)

        if let open = fence {
            if isClosingFence(text, line, open) {
                tokens.append(Token(.codeFence, r))
                fence = nil
            } else if r.length > 0 {
                tokens.append(Token(.codeBlock, r))
            }
            return
        }
        if let opening = fenceOpening(text, line) {
            tokens.append(Token(.codeFence, r))
            fence = opening
            return
        }
        guard r.length > 0 else { return }

        let s = text.substring(with: r) as NSString
        let full = NSRange(location: 0, length: s.length)
        func shifted(_ x: NSRange) -> NSRange { NSRange(location: x.location + r.location, length: x.length) }

        // Horizontale Linie
        if Regex.hr.firstMatch(in: s as String, range: full) != nil {
            tokens.append(Token(.horizontalRule, r))
            return
        }

        // Tabellen-Trennzeile
        if Regex.tableDelimiter.firstMatch(in: s as String, range: full) != nil, s.contains("-") {
            tokens.append(Token(.tableDelimiter, r))
            return
        }

        // HTML-Blockzeile
        if Regex.htmlLine.firstMatch(in: s as String, range: full) != nil {
            tokens.append(Token(.html, r))
            return
        }

        var inlineStart = 0

        // Überschrift
        if let m = Regex.heading.firstMatch(in: s as String, range: full) {
            let marks = m.range(at: 1)
            tokens.append(Token(.heading(marks.length), r))
            tokens.append(Token(.marker, shifted(marks)))
            inlineStart = NSMaxRange(marks)
        } else {
            // Zitat
            if let m = Regex.quote.firstMatch(in: s as String, range: full) {
                tokens.append(Token(.blockquote, r))
                tokens.append(Token(.marker, shifted(m.range)))
                inlineStart = NSMaxRange(m.range)
            }
            // Liste und Checkliste
            let rest = NSRange(location: inlineStart, length: s.length - inlineStart)
            if let m = Regex.list.firstMatch(in: s as String, range: rest) {
                tokens.append(Token(.listMarker, shifted(m.range(at: 1))))
                inlineStart = NSMaxRange(m.range)
                if m.range(at: 2).location != NSNotFound {
                    tokens.append(Token(.taskBox, shifted(m.range(at: 2))))
                    inlineStart = NSMaxRange(m.range(at: 2))
                }
            }
        }

        inlineTokens(s, from: inlineStart, offset: r.location, into: &tokens)
    }

    // MARK: - Inline

    private static func inlineTokens(_ s: NSString, from start: Int, offset: Int, into tokens: inout [Token]) {
        guard start < s.length else { return }
        let str = s as String
        let range = NSRange(location: start, length: s.length - start)
        var occupied = IndexSet()
        func free(_ x: NSRange) -> Bool { !occupied.intersects(integersIn: x.location..<NSMaxRange(x)) }
        func take(_ x: NSRange) { occupied.insert(integersIn: x.location..<NSMaxRange(x)) }
        func add(_ kind: Kind, _ x: NSRange) {
            tokens.append(Token(kind, NSRange(location: x.location + offset, length: x.length)))
        }

        // Escapes zuerst, damit \* nicht als Hervorhebung zählt.
        for m in Regex.escape.matches(in: str, range: range) {
            add(.marker, NSRange(location: m.range.location, length: 1))
            take(m.range)
        }

        for m in Regex.codeSpan.matches(in: str, range: range) where free(m.range) {
            add(.codeSpan, m.range)
            add(.marker, m.range(at: 1))
            add(.marker, m.range(at: 3))
            take(m.range)
        }

        for m in Regex.autolink.matches(in: str, range: range) where free(m.range) {
            add(.linkURL, m.range)
            take(m.range)
        }

        for m in Regex.footnote.matches(in: str, range: range) where free(m.range) {
            add(.footnote, m.range)
            take(m.range)
        }

        for m in Regex.link.matches(in: str, range: range) where free(m.range) {
            let bang = m.range(at: 1)
            if bang.location != NSNotFound { add(.marker, bang) }
            let textRange = m.range(at: 2)
            add(.marker, NSRange(location: textRange.location - 1, length: 1))
            add(.linkText, textRange)
            add(.marker, NSRange(location: NSMaxRange(textRange), length: 1))
            let target = m.range(at: 3)
            add(.linkURL, target)
            // Nur das Ziel sperren; im Linktext darf weiter hervorgehoben werden.
            take(target)
        }

        for m in Regex.bareURL.matches(in: str, range: range) where free(m.range) {
            add(.linkURL, m.range)
            take(m.range)
        }

        for m in Regex.inlineHTML.matches(in: str, range: range) where free(m.range) {
            add(.html, m.range)
            take(m.range)
        }

        for (regex, kind) in [(Regex.strong, Kind.strong), (Regex.strike, .strikethrough), (Regex.emphasisStar, .emphasis), (Regex.emphasisUnderscore, .emphasis)] {
            for m in regex.matches(in: str, range: range) where free(m.range) {
                add(kind, m.range)
                add(.marker, m.range(at: 1))
                add(.marker, m.range(at: 3))
                take(m.range(at: 1))
                take(m.range(at: 3))
            }
        }

        // Tabellen-Trenner
        if s.range(of: "|").location != NSNotFound, Regex.tableRow.firstMatch(in: str, range: range) != nil {
            for m in Regex.pipe.matches(in: str, range: range) where free(m.range) {
                add(.marker, m.range)
            }
        }
    }

    // MARK: - Reguläre Ausdrücke

    private enum Regex {
        static func make(_ pattern: String) -> NSRegularExpression {
            // swiftlint:disable:next force_try
            try! NSRegularExpression(pattern: pattern, options: [])
        }
        static let hr = make(#"^ {0,3}([-*_])(?:[ \t]*\1){2,}[ \t]*$"#)
        static let tableDelimiter = make(#"^ {0,3}\|?(?:[ \t]*:?-+:?[ \t]*\|)+(?:[ \t]*:?-+:?[ \t]*)?\|?[ \t]*$"#)
        static let htmlLine = make(#"^ {0,3}<(?:/?[A-Za-z][A-Za-z0-9-]*(?:\s[^>]*)?/?>|!--.*?-->|!--)\s*$"#)
        static let heading = make(#"^ {0,3}(#{1,6})(?=[ \t]|$)"#)
        static let quote = make(#"^ {0,3}(?:>[ \t]?)+"#)
        static let list = make(#"\G[ \t]*([-*+]|\d{1,9}[.)])[ \t]+(\[[ xX]\](?=[ \t]|$))?"#)
        static let escape = make(#"\\[\\`*_{}\[\]()#+\-.!|~<>]"#)
        static let codeSpan = make(#"(`+)(?!`)(.+?)(?<!`)(\1)(?!`)"#)
        static let autolink = make(#"<(?:https?|mailto|ftp):[^\s>]+>"#)
        static let footnote = make(#"\[\^[^\]\s]+\](?::)?"#)
        static let link = make(#"(!)?\[([^\]\n]*)\]\(([^)\n]*)\)"#)
        static let bareURL = make(#"(?<![(<\w])https?://[^\s<>()]+[^\s<>().,;:!?'"]"#)
        static let inlineHTML = make(#"</?[A-Za-z][A-Za-z0-9-]*(?:\s[^<>]*)?/?>"#)
        static let strong = make(#"(\*\*|__)(?=\S)(.+?)(?<=\S)(\1)"#)
        static let strike = make(#"(~~)(?=\S)(.+?)(?<=\S)(~~)"#)
        static let emphasisStar = make(#"(?<![*\\])(\*)(?=[^\s*])(.+?)(?<=[^\s*])(\*)(?!\*)"#)
        static let emphasisUnderscore = make(#"(?<![\w_\\])(_)(?=[^\s_])(.+?)(?<=[^\s_])(_)(?![\w_])"#)
        static let tableRow = make(#"^\s*\|.*\|\s*$|^[^|]+\|[^|]+"#)
        static let pipe = make(#"(?<!\\)\|"#)
    }
}
