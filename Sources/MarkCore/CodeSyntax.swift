import Foundation

/// Schneller, fehlertoleranter Tokenizer für die dezente Hervorhebung von Quelltexten im Editor.
/// Wie `MarkdownSyntax` kein Parser: Er erkennt Kommentare, Zeichenketten, Zahlen und
/// Schlüsselwörter anhand der Beschreibung in `CodeLanguage`. Alle Bereiche sind UTF-16-Offsets.
public enum CodeSyntax {
    public enum Kind: Sendable {
        case keyword, type, constant, number, string, comment, variable
        /// Schlüssel, Attribute, CSS-Eigenschaften, Annotationen.
        case key
        case inserted, deleted
    }

    public struct Token: Equatable, Sendable {
        public var kind: Kind
        public var range: NSRange
        public init(_ kind: Kind, _ range: NSRange) {
            self.kind = kind
            self.range = range
        }
    }

    /// Alle Tokens, aufsteigend nach Beginn. Ein Token darf in einem früheren liegen
    /// (Variable in einer Zeichenkette); es hat dann Vorrang.
    public static func tokens(in text: NSString, language: CodeLanguage) -> [Token] {
        var units = [UInt16](repeating: 0, count: text.length)
        if text.length > 0 { text.getCharacters(&units, range: NSRange(location: 0, length: text.length)) }
        var lexer = Lexer(units, language)
        lexer.run()
        return lexer.tokens
    }

    /// Der Bereich (in neuen Offsets), in dem sich die Einfärbung durch eine Bearbeitung
    /// geändert hat. Öffnet oder schließt sie z. B. einen Blockkommentar, reicht er bis dorthin,
    /// wo alte und neue Tokens wieder übereinstimmen.
    public static func changedRange(old: [Token], new: [Token], edited: NSRange, delta: Int) -> NSRange {
        let limit = min(old.count, new.count)
        var prefix = 0
        while prefix < limit, old[prefix] == new[prefix], NSMaxRange(new[prefix].range) <= edited.location { prefix += 1 }
        var suffix = 0
        while suffix < limit - prefix {
            let a = new[new.count - 1 - suffix], b = old[old.count - 1 - suffix]
            guard a.kind == b.kind, a.range.length == b.range.length, a.range.location == b.range.location + delta,
                  a.range.location >= NSMaxRange(edited) else { break }
            suffix += 1
        }
        var start = edited.location
        var end = NSMaxRange(edited)
        for token in new[prefix..<(new.count - suffix)] {
            start = min(start, token.range.location)
            end = max(end, NSMaxRange(token.range))
        }
        for token in old[prefix..<(old.count - suffix)] {
            start = min(start, token.range.location)
            end = max(end, NSMaxRange(token.range) + delta)
        }
        return NSRange(location: start, length: max(0, end - start))
    }
}

// MARK: - Zeichen

private let newline: UInt16 = 0x0A
private let carriageReturn: UInt16 = 0x0D

private func ch(_ c: Character) -> UInt16 { c.utf16.first! }

private extension UInt16 {
    var isNewline: Bool { self == 0x0A || self == 0x0D }
    var isBlank: Bool { self == 0x20 || self == 0x09 }
    var isSpace: Bool { isNewline || isBlank }
    var isDigit: Bool { self >= 0x30 && self <= 0x39 }
    var isUpper: Bool { self >= 0x41 && self <= 0x5A }
    var isLower: Bool { self >= 0x61 && self <= 0x7A }
    var isLetter: Bool { isUpper || isLower }
    var isWordStart: Bool { isLetter || self == 0x5F || self >= 0x80 }
    var isWord: Bool { isWordStart || isDigit }
}

// MARK: - Lexer

private struct Lexer {
    let s: [UInt16]
    let n: Int
    let language: CodeLanguage
    var i = 0
    var tokens: [CodeSyntax.Token] = []
    /// Obergrenze für das Vorausschauen nach Stringenden, damit kaputte Dateien linear bleiben.
    private var budget: Int
    /// Das letzte bedeutsame Zeichen beendete einen Wert: `/` ist dann eine Division.
    private var afterValue = false
    private var pendingHeredocs: [(terminator: [UInt16], indented: Bool)] = []

    init(_ units: [UInt16], _ language: CodeLanguage) {
        s = units
        n = units.count
        self.language = language
        budget = units.count * 8 + 10_000
    }

    mutating func run() {
        switch language.mode {
        case .generic: generic()
        case .yaml: eachLine { $0.yamlLine(end: $1) }
        case .ini: eachLine { $0.iniLine(end: $1) }
        case .markup: markup()
        case .css: css()
        case .diff: eachLine { $0.diffLine(end: $1) }
        }
    }

    // MARK: Helfer

    func at(_ index: Int) -> UInt16 { index >= 0 && index < n ? s[index] : 0 }

    func matches(_ pattern: [UInt16], at index: Int) -> Bool {
        guard index + pattern.count <= n else { return false }
        for k in 0..<pattern.count where s[index + k] != pattern[k] { return false }
        return true
    }

    mutating func add(_ kind: CodeSyntax.Kind, _ from: Int, _ to: Int) {
        guard to > from else { return }
        tokens.append(.init(kind, NSRange(location: from, length: to - from)))
    }

    func string(_ from: Int, _ to: Int) -> String { String(decoding: s[from..<to], as: UTF16.self) }

    func lineEnd(_ from: Int) -> Int {
        var k = from
        while k < n, !s[k].isNewline { k += 1 }
        return k
    }

    func onlyBlanksBefore(_ index: Int) -> Bool {
        var k = index - 1
        while k >= 0, s[k].isBlank { k -= 1 }
        return k < 0 || s[k].isNewline
    }

    func wordEnd(_ from: Int) -> Int {
        var k = from
        while k < n, s[k].isWord { k += 1 }
        return k
    }

    // MARK: Kommentare und Zeichenketten

    /// Kommentar an der aktuellen Stelle; rückt `i` dahinter.
    mutating func comment() -> Bool {
        for block in language.blockComments where matches(block.open, at: i) {
            let start = i
            var depth = 1
            i += block.open.count
            while i < n, depth > 0 {
                if matches(block.close, at: i) {
                    depth -= 1
                    i += block.close.count
                } else if language.nestedComments, matches(block.open, at: i) {
                    depth += 1
                    i += block.open.count
                } else {
                    i += 1
                }
            }
            add(.comment, start, i)
            return true
        }
        for open in language.lineComments where matches(open, at: i) {
            if language.commentNeedsBoundary, i > 0, !s[i - 1].isSpace, !";()&|".utf16.contains(s[i - 1]) { continue }
            let end = lineEnd(i)
            add(.comment, i, end)
            i = end
            return true
        }
        return false
    }

    /// Ende der Zeichenkette, die bei `start` mit `rule` beginnt, oder `nil`, wenn sie nicht
    /// (bzw. nicht in derselben Zeile) geschlossen wird.
    mutating func stringEnd(_ rule: CodeLanguage.StringRule, from start: Int, depth: Int = 0) -> Int? {
        guard depth < 16, budget > 0 else { return nil }
        var k = start + rule.open.count
        defer { budget -= k - start }
        while k < n {
            if let interpolation = rule.interpolation, matches(interpolation, at: k) {
                guard let end = interpolationEnd(from: k + interpolation.count, open: interpolation.last!,
                                                 multiline: rule.multiline, depth: depth) else { return nil }
                k = end
                continue
            }
            let c = s[k]
            if c == rule.escape {
                if !rule.multiline, at(k + 1).isNewline, at(k + 1) != 0 {
                    k += 1 // Fortsetzungszeile: „\“ am Zeilenende
                    if at(k) == carriageReturn, at(k + 1) == newline { k += 1 }
                    k += 1
                } else {
                    k += 2
                }
                continue
            }
            if matches(rule.close, at: k) { return k + rule.close.count }
            if c.isNewline, !rule.multiline { return nil }
            k += 1
        }
        return nil
    }

    private mutating func interpolationEnd(from start: Int, open: UInt16, multiline: Bool, depth: Int) -> Int? {
        let close = open == ch("{") ? ch("}") : ch(")")
        var level = 1
        var k = start
        while k < n {
            let c = s[k]
            if c.isNewline, !multiline { return nil }
            if c == open { level += 1 }
            if c == close {
                level -= 1
                if level == 0 { return k + 1 }
            }
            if let rule = language.strings.first(where: { matches($0.open, at: k) }) {
                guard let end = stringEnd(rule, from: k, depth: depth + 1) else { return nil }
                k = end
                continue
            }
            k += 1
        }
        return nil
    }

    /// Zeichenkette an der aktuellen Stelle; rückt `i` dahinter. `limit` begrenzt auf eine Zeile.
    mutating func stringLiteral() -> Bool {
        for rule in language.strings where matches(rule.open, at: i) {
            guard let end = stringEnd(rule, from: i) else { continue }
            let start = i
            if language.stringKeys {
                var k = end
                while k < n, s[k].isSpace { k += 1 }
                add(at(k) == ch(":") ? .key : .string, start, end)
            } else {
                add(.string, start, end)
                if rule.showsVariables { variables(in: start + rule.open.count, end - rule.close.count) }
            }
            i = end
            return true
        }
        return false
    }

    private mutating func variables(in from: Int, _ to: Int) {
        var k = from
        while k < to {
            if s[k] == ch("\\") { k += 2; continue }
            if s[k] == ch("$"), let end = variableEnd(k), end <= to {
                add(.variable, k, end)
                k = end
            } else {
                k += 1
            }
        }
    }

    /// Klammerpaare ab `start` bis zum Zeilenende: zu jeder öffnenden Klammer das Ende ihres
    /// Paars (relativ zu `start`), sonst 0.
    private struct BracketLine {
        let start: Int
        let ends: [Int32]
    }
    /// Je öffnender Klammer die zuletzt untersuchte Zeile.
    private var bracketLines: [UInt16: BracketLine] = [:]

    /// Ende des Klammerpaars, das bei `start` beginnt, sofern es in derselben Zeile schließt.
    /// Die Paare einer Zeile werden nur einmal ermittelt, sonst liefe jedes offene `${` bis zum Zeilenende.
    private mutating func bracketEnd(_ start: Int, close: UInt16) -> Int? {
        let open = s[start]
        func end(in line: BracketLine) -> Int? {
            let end = line.ends[start - line.start]
            return end > 0 ? line.start + Int(end) : nil
        }
        if let line = bracketLines[open], start >= line.start, start < line.start + line.ends.count { return end(in: line) }
        var ends = [Int32](repeating: 0, count: lineEnd(start) - start)
        var stack: [Int] = []
        for k in ends.indices {
            if s[start + k] == open { stack.append(k) }
            if s[start + k] == close, let begin = stack.popLast() { ends[begin] = Int32(k + 1) }
        }
        let line = BracketLine(start: start, ends: ends)
        bracketLines[open] = line
        return end(in: line)
    }

    /// Ende einer Variablen, die bei `start` mit `$` beginnt.
    mutating func variableEnd(_ start: Int) -> Int? {
        let next = at(start + 1)
        if next.isWordStart {
            return wordEnd(start + 1)
        }
        if next == ch("{") || (language.parenVariables && next == ch("(")) {
            return bracketEnd(start + 1, close: next == ch("{") ? ch("}") : ch(")"))
        }
        if next.isDigit || "@*#?$!-<^".utf16.contains(next) { return start + 2 }
        return nil
    }

    // MARK: Zahlen und Wörter

    mutating func number() {
        let start = i
        let hex = s[i] == ch("0") && (at(i + 1) | 0x20) == ch("x")
        i += 1
        while i < n {
            let c = s[i]
            if c.isDigit || c.isLetter || c == ch("_") {
                i += 1
            } else if c == ch("."), at(i + 1).isDigit {
                i += 1
            } else if c == ch("+") || c == ch("-"), !hex, (s[i - 1] | 0x20) == ch("e"), at(i + 1).isDigit {
                i += 1
            } else {
                break
            }
        }
        add(.number, start, i)
    }

    /// Schlüsselwörter, nach denen `/` einen regulären Ausdruck beginnt.
    private static let operatorWords: Set<String> = [
        "return", "typeof", "case", "in", "of", "delete", "void", "throw", "new", "else", "do", "and", "or", "not",
        "if", "unless", "when", "while", "until", "yield", "await",
    ]

    mutating func word() {
        let start = i
        i = wordEnd(i)
        if at(i) == ch("?") && language.keywords.contains(string(start, i) + "?") { i += 1 }
        let before = at(start - 1), after = at(i)
        afterValue = true

        if language.shellWords {
            // Teile von Pfaden, Optionen und Zuweisungen (`--in`, `do.sh`, `if=…`) sind keine Schlüsselwörter.
            if "-/.=:".utf16.contains(before) && before != 0 { return }
            if "-/.=".utf16.contains(after) && after != 0 { return }
        } else if before == ch("."), at(start - 2) != ch(".") {
            return // Zugriff auf ein Element: `x.default`
        }

        // Lange Bezeichner können keine Schlüsselwörter sein; spart das Anlegen der Zeichenkette.
        if i - start <= 24 {
            var text = string(start, i)
            if language.caseInsensitive { text = text.lowercased() }
            if language.keywords.contains(text) {
                afterValue = !Self.operatorWords.contains(text)
                return add(.keyword, start, i)
            }
            if language.constants.contains(text) { return add(.constant, start, i) }
            if language.types.contains(text) { return add(.type, start, i) }
        }
        if language.capitalizedTypes, s[start].isUpper,
           i - start == 1 || s[start..<i].contains(where: \.isLower) {
            add(.type, start, i)
        }
    }

    // MARK: Programmiersprachen

    mutating func generic() {
        if matches([ch("#"), ch("!")], at: 0) {
            i = lineEnd(0)
            add(.comment, 0, i)
        } else if language.lineStartKeys {
            makeTarget()
        }
        while i < n {
            let c = s[i]
            if c.isNewline {
                i += 1
                if c == carriageReturn, at(i) == newline { i += 1 }
                if !pendingHeredocs.isEmpty { heredocBodies() }
                if language.lineStartKeys { makeTarget() }
                continue
            }
            if c.isBlank { i += 1; continue }
            if c == ch("#"), language.preprocessor, onlyBlanksBefore(i) {
                let start = i
                i += 1
                while i < n, s[i].isBlank { i += 1 }
                i = wordEnd(i)
                add(.keyword, start, i)
                continue
            }
            if comment() { continue }
            if language.heredoc != .none, c == ch("<"), heredocStart() { continue }
            if stringLiteral() { afterValue = true; continue }
            if c == ch("'"), language.charLiterals, charLiteral() { continue }
            if c == ch("/"), language.regexLiterals, !afterValue, regexLiteral() { afterValue = true; continue }
            if c.isDigit { number(); afterValue = true; continue }
            if c == ch("$"), language.dollarVariables, let end = variableEnd(i) {
                add(.variable, i, end)
                i = end
                afterValue = true
                continue
            }
            if c == ch("@"), language.annotations, at(i + 1).isWordStart, !at(i - 1).isWord {
                let start = i
                i = wordEnd(i + 1)
                add(.key, start, i)
                continue
            }
            if c.isWordStart { word(); continue }
            if c == ch("\\"), language.shellWords, !at(i + 1).isNewline { i += 2; continue }
            afterValue = c == ch(")") || c == ch("]") || c == ch("}")
            i += 1
        }
    }

    private mutating func charLiteral() -> Bool {
        var k = i + 1
        if at(k) == ch("\\") {
            k += 2
            while k < n, k - i < 12, s[k] != ch("'"), !s[k].isNewline { k += 1 }
        } else {
            // Zeichen außerhalb der BMP belegen zwei Einheiten.
            k += at(k) >= 0xD800 && at(k) < 0xDC00 ? 2 : 1
        }
        guard at(k) == ch("'") else { return false }
        add(.string, i, k + 1)
        i = k + 1
        return true
    }

    private mutating func regexLiteral() -> Bool {
        // `</div>` und `<br />` in JSX sind keine regulären Ausdrücke.
        guard at(i - 1) != ch("<"), at(i + 1) != ch(">"), !at(i + 1).isSpace, budget > 0 else { return false }
        var k = i + 1
        let start = i
        defer { budget -= k - start }
        var inClass = false
        while k < n, !s[k].isNewline {
            let c = s[k]
            if c == ch("\\") { k += 2; continue }
            if c == ch("[") { inClass = true }
            if c == ch("]") { inClass = false }
            if c == ch("/"), !inClass {
                k += 1
                while k < n, s[k].isLetter { k += 1 }
                add(.string, i, k)
                i = k
                return true
            }
            k += 1
        }
        return false
    }

    // MARK: Heredocs

    /// `<<EOF`, `<<-'EOF'`, `<<~EOS`, `<<<PHP`: merkt sich das Ende; der Text beginnt in der nächsten Zeile.
    private mutating func heredocStart() -> Bool {
        let arrows = language.heredoc == .php ? 3 : 2
        for k in 0..<arrows where at(i + k) != ch("<") { return false }
        guard at(i + arrows) != ch("<"), at(i - 1) != ch("<") else { return false }
        let start = i
        var k = i + arrows
        var indented = language.heredoc == .php
        if at(k) == ch("-") || at(k) == ch("~") { indented = true; k += 1 }
        if language.heredoc != .strict { while k < n, s[k].isBlank { k += 1 } }
        let quote = at(k)
        let quoted = quote == ch("'") || quote == ch("\"")
        if quoted { k += 1 }
        let name = k
        guard at(k).isWordStart else { return false }
        // `array << element` in Ruby ist kein Heredoc.
        if language.heredoc == .strict, !quoted, !at(k).isUpper { return false }
        k = wordEnd(k)
        let terminator = Array(s[name..<k])
        if quoted {
            guard at(k) == quote else { return false }
            k += 1
        }
        add(.string, start, k)
        pendingHeredocs.append((terminator, indented))
        i = k
        return true
    }

    private mutating func heredocBodies() {
        let pending = pendingHeredocs
        pendingHeredocs = []
        for (terminator, indented) in pending {
            let start = i
            var line = i
            var end: Int?
            budget -= 1
            while line < n, budget > 0 {
                let stop = lineEnd(line)
                var k = line
                if indented { while k < stop, s[k].isBlank { k += 1 } }
                if matches(terminator, at: k), k + terminator.count == stop
                    || (language.heredoc == .php && !at(k + terminator.count).isWord) {
                    end = k + terminator.count
                    break
                }
                budget -= stop - line + 1
                line = stop + 1
            }
            // Ohne Ende (z. B. `1 << x`) bleibt der Rest normal eingefärbt.
            guard let end else { return }
            add(.string, start, end)
            i = end
        }
    }

    // MARK: Make

    /// `ziel: …` am Zeilenanfang; Zuweisungen (`:=`) zählen nicht.
    private mutating func makeTarget() {
        guard i < n, !s[i].isSpace, s[i] != ch("#") else { return }
        let end = lineEnd(i)
        guard let colon = s[i..<end].firstIndex(of: ch(":")), at(colon + 1) != ch("="),
              !s[i..<colon].contains(ch("=")), !s[i..<colon].contains(ch("$")) else { return }
        add(.key, i, colon)
        i = colon
    }

    // MARK: Zeilenweise Formate

    private mutating func eachLine(_ body: (inout Lexer, Int) -> Void) {
        while i < n {
            let start = i
            let end = lineEnd(i)
            body(&self, end)
            // Eine mehrzeilige Zeichenkette darf über das Zeilenende hinausgehen.
            if i <= end { i = end + 1 }
            if i <= start { i = start + 1 }
        }
    }

    private mutating func diffLine(end: Int) {
        func has(_ prefix: String) -> Bool { matches(Array(prefix.utf16), at: i) }
        if has("+++ ") || has("--- ") || has("diff ") || has("index ") || has("new file") || has("deleted file")
            || has("similarity ") || has("rename ") {
            add(.comment, i, end)
        } else if has("@@") {
            add(.keyword, i, end)
        } else if has("+") {
            add(.inserted, i, end)
        } else if has("-") {
            add(.deleted, i, end)
        }
    }

    /// Wert bis zum Zeilenende: Zeichenketten, Kommentar, sonst Zahl oder Konstante als Ganzes.
    private mutating func value(end: Int, comments: [UInt16], yaml: Bool) {
        var plainStart: Int?
        func flush(_ lexer: inout Lexer, _ to: Int) {
            guard let from = plainStart else { return }
            plainStart = nil
            var last = to
            while last > from, lexer.s[last - 1].isBlank { last -= 1 }
            guard last - from <= 40 else { return }
            let text = lexer.string(from, last)
            if lexer.language.constants.contains(text) { lexer.add(.constant, from, last) }
            else if lexer.isNumber(from, last) { lexer.add(.number, from, last) }
        }
        while i < end {
            let c = s[i]
            if comments.contains(c), i == 0 || at(i - 1).isSpace {
                flush(&self, i)
                add(.comment, i, end)
                i = end
                return
            }
            if plainStart == nil, c == ch("\"") || c == ch("'") {
                if stringLiteral() { continue }
            }
            if "[]{},".utf16.contains(c) {
                flush(&self, i)
                i += 1
                continue
            }
            if c.isBlank, plainStart == nil { i += 1; continue }
            if yaml, plainStart == nil, "&*!".utf16.contains(c), !at(i + 1).isSpace {
                let start = i
                while i < end, !s[i].isSpace, s[i] != ch(",") { i += 1 }
                add(.variable, start, i)
                continue
            }
            if plainStart == nil { plainStart = i }
            i += 1
        }
        flush(&self, end)
    }

    private func isNumber(_ from: Int, _ to: Int) -> Bool {
        var k = from
        if at(k) == ch("-") || at(k) == ch("+") { k += 1 }
        guard k < to, s[k].isDigit else { return false }
        return s[k..<to].allSatisfy { $0.isDigit || "._:-eExX".utf16.contains($0) || ($0 | 0x20) >= 0x61 && ($0 | 0x20) <= 0x66 }
    }

    /// Einrückung des Schlüssels, dessen Blocktext (`|` bzw. `>`) gerade läuft.
    private var yamlBlockIndent: Int?

    private mutating func yamlLine(end: Int) {
        let lineStart = i
        while i < end, s[i].isBlank { i += 1 }
        if i == end { return }
        if let indent = yamlBlockIndent {
            if i - lineStart > indent { i = end; return }
            yamlBlockIndent = nil
        }
        if i == lineStart, matches(Array("---".utf16), at: i) || matches(Array("...".utf16), at: i) || s[i] == ch("%") {
            add(.comment, i, end)
            return
        }
        while at(i) == ch("-"), i + 1 == end || at(i + 1).isBlank {
            i += 1
            while i < end, s[i].isBlank { i += 1 }
        }
        var column = i - lineStart
        if let colon = yamlKeyEnd(end: end) {
            add(.key, i, colon)
            i = colon + 1
            while i < end, s[i].isBlank { i += 1 }
        } else {
            column = max(0, column - 1)
        }
        if i < end, s[i] == ch("|") || s[i] == ch(">") {
            yamlBlockIndent = column
        }
        value(end: end, comments: [ch("#")], yaml: true)
    }

    private func yamlKeyEnd(end: Int) -> Int? {
        var k = i
        let quote = at(k)
        if quote == ch("\"") || quote == ch("'") {
            k += 1
            while k < end, s[k] != quote { k += 1 }
            k += 1
            return k < end && s[k] == ch(":") && (k + 1 == end || s[k + 1].isBlank) ? k : nil
        }
        guard !"{[#&*!|>".utf16.contains(quote) else { return nil }
        while k < end {
            if s[k] == ch(":"), k + 1 == end || s[k + 1].isBlank { return k > i ? k : nil }
            if s[k] == ch("#"), at(k - 1).isBlank { return nil }
            k += 1
        }
        return nil
    }

    private mutating func iniLine(end: Int) {
        while i < end, s[i].isBlank { i += 1 }
        guard i < end else { return }
        if s[i] == ch("#") || s[i] == ch(";") { return add(.comment, i, end) }
        if s[i] == ch("["), let close = s[i..<end].lastIndex(of: ch("]")),
           s[(close + 1)..<end].first(where: { !$0.isBlank }).map({ $0 == ch("#") || $0 == ch(";") }) ?? true {
            add(.keyword, i, close + 1)
            i = close + 1
            return value(end: end, comments: [ch("#"), ch(";")], yaml: false)
        }
        // Schlüssel: alles vor dem ersten `=` (oder `: `), sofern es wie ein Name aussieht.
        var k = i
        while k < end, s[k].isWord || "-.\"' /*".utf16.contains(s[k]) { k += 1 }
        if k < end, k > i, s[k] == ch("=") || (s[k] == ch(":") && at(k + 1).isSpace) {
            var keyEnd = k
            while keyEnd > i, s[keyEnd - 1].isBlank { keyEnd -= 1 }
            add(.key, i, keyEnd)
            i = k + 1
        }
        value(end: end, comments: [ch("#")], yaml: false)
    }

    // MARK: XML

    private mutating func markup() {
        let commentOpen = Array("<!--".utf16), commentClose = Array("-->".utf16)
        let cdataOpen = Array("<![CDATA[".utf16), cdataClose = Array("]]>".utf16)
        func find(_ pattern: [UInt16], from: Int) -> Int {
            var k = from
            while k < n { if matches(pattern, at: k) { return k + pattern.count }; k += 1 }
            return n
        }
        while i < n {
            let c = s[i]
            if c == ch("&") {
                var k = i + 1
                while k < n, k - i < 12, s[k].isWord || s[k] == ch("#") { k += 1 }
                if at(k) == ch(";") { add(.constant, i, k + 1); i = k + 1 } else { i += 1 }
                continue
            }
            guard c == ch("<") else { i += 1; continue }
            if matches(commentOpen, at: i) {
                let end = find(commentClose, from: i + 4)
                add(.comment, i, end)
                i = end
            } else if matches(cdataOpen, at: i) {
                let end = find(cdataClose, from: i)
                add(.string, i, end)
                i = end
            } else if at(i + 1) == ch("?") || at(i + 1) == ch("!") {
                let end = find([ch(">")], from: i)
                add(.comment, i, end)
                i = end
            } else {
                tag()
            }
        }
    }

    private func nameEnd(_ from: Int) -> Int {
        var k = from
        while k < n, s[k].isWord || "-.:@#".utf16.contains(s[k]) { k += 1 }
        return k
    }

    private mutating func tag() {
        i += 1
        if at(i) == ch("/") { i += 1 }
        guard at(i).isWordStart else { return }
        let start = i
        i = nameEnd(i)
        add(.keyword, start, i)
        while i < n, s[i] != ch(">"), s[i] != ch("<") {
            let c = s[i]
            if c == ch("\"") || c == ch("'") {
                var k = i + 1
                while k < n, s[k] != c, s[k] != ch("<") { k += 1 }
                guard at(k) == c else { i += 1; continue }
                add(.string, i, k + 1)
                i = k + 1
            } else if c.isWordStart || c == ch(":") || c == ch("@") {
                let start = i
                i = max(i + 1, nameEnd(i))
                add(.key, start, i)
            } else {
                i += 1
            }
        }
    }

    // MARK: CSS

    private mutating func css() {
        var depth = 0
        var statementStart = true
        func wordEnd(_ from: Int) -> Int {
            var k = from
            while k < n, s[k].isWord || s[k] == ch("-") { k += 1 }
            return k
        }
        while i < n {
            let c = s[i]
            if c.isSpace { i += 1; continue }
            // `//` in einer Adresse (`url(https://…)`) ist kein Kommentar.
            if c == ch("/"), !(at(i - 1) == ch(":") && at(i + 1) == ch("/")), comment() { continue }
            if stringLiteral() { statementStart = false; continue }
            let start = i
            switch c {
            case ch("{"): depth += 1; statementStart = true; i += 1
            case ch("}"): depth = max(0, depth - 1); statementStart = true; i += 1
            case ch(";"): statementStart = true; i += 1
            case ch("@"), ch("!"):
                i = wordEnd(i + 1)
                add(.keyword, start, i)
                statementStart = false
            case ch("$") where language.dollarVariables:
                i = wordEnd(i + 1)
                add(.variable, start, i)
                statementStart = false
            case ch("#") where !statementStart && depth > 0 && at(i + 1) != ch("{"):
                i = wordEnd(i + 1)
                let digits = s[(start + 1)..<i]
                if [3, 4, 6, 8].contains(digits.count), digits.allSatisfy({ $0.isDigit || (($0 | 0x20) >= 0x61 && ($0 | 0x20) <= 0x66) }) {
                    add(.number, start, i)
                }
            case _ where c.isDigit || (c == ch(".") && at(i + 1).isDigit):
                i += 1
                while i < n, s[i].isWord || s[i] == ch("%") || (s[i] == ch(".") && at(i + 1).isDigit) { i += 1 }
                if depth > 0 { add(.number, start, i) }
                statementStart = false
            case _ where c.isWordStart || c == ch("-"):
                i = max(i + 1, wordEnd(i))
                let custom = c == ch("-") && at(start + 1) == ch("-")
                if depth > 0, statementStart, isProperty(from: i) {
                    add(custom ? .variable : .key, start, i)
                } else if custom {
                    add(.variable, start, i)
                }
                statementStart = false
            default:
                statementStart = false
                i += 1
            }
        }
    }

    /// Unterscheidet `color: red;` von der verschachtelten Auswahl `a:hover {`.
    private func isProperty(from: Int) -> Bool {
        var k = from
        while k < n, s[k].isSpace { k += 1 }
        guard at(k) == ch(":") else { return false }
        let limit = min(n, k + 2000)
        while k < limit {
            if s[k] == ch(";") || s[k] == ch("}") { return true }
            if s[k] == ch("{") { return at(k - 1) == ch("#") }
            k += 1
        }
        return true
    }
}
