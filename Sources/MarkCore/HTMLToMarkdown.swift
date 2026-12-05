import Foundation
@preconcurrency import libxml2

/// HTML → Markdown (GitHub-Variante).
///
/// Geparst wird mit dem HTML-Parser von libxml2 (Teil von macOS): fehlertolerant, kennt
/// HTML5-Elemente und lädt nichts aus dem Netz. Der Baum wird in eine kleine Swift-Struktur
/// übernommen und dann in Markdown umgesetzt.
///
/// Gibt es genau ein `<main>` bzw. `<article>`, wird nur dieses übernommen; Navigation,
/// Skripte, Stile und Formularelemente werden ausgelassen.
public enum HTMLToMarkdown {
    public static func convert(_ html: String) -> String {
        guard let root = parse(html) else { return "" }
        let content = contentRoot(root)
        var result = Renderer().blocks(content.children).joined(separator: "\n\n")
        while result.contains("\n\n\n") {
            result = result.replacingOccurrences(of: "\n\n\n", with: "\n\n")
        }
        result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? "" : result + "\n"
    }

    // MARK: - Baum

    final class Element {
        let name: String
        let attributes: [String: String]
        var children: [Node] = []

        init(name: String, attributes: [String: String]) {
            self.name = name
            self.attributes = attributes
        }

        func elements(named names: Set<String>) -> [Element] {
            var result: [Element] = []
            for case .element(let child) in children {
                if names.contains(child.name) { result.append(child) }
                result.append(contentsOf: child.elements(named: names))
            }
            return result
        }

        var textContent: String {
            children.map { node in
                switch node {
                case .text(let t): t
                case .element(let e): e.name == "br" ? "\n" : e.textContent
                }
            }.joined()
        }
    }

    enum Node {
        case element(Element)
        case text(String)
    }

    static func parse(_ html: String) -> Element? {
        let options = Int32(HTML_PARSE_RECOVER.rawValue | HTML_PARSE_NOERROR.rawValue | HTML_PARSE_NOWARNING.rawValue
            | HTML_PARSE_NONET.rawValue | HTML_PARSE_NOIMPLIED.rawValue) | Int32(1 << 21) // HTML_PARSE_IGNORE_ENC
        let wrapped = "<html><body>" + html + "</body></html>"
        guard let doc = wrapped.withCString({ htmlReadMemory($0, Int32(strlen($0)), nil, "UTF-8", options) }) else {
            return nil
        }
        defer { xmlFreeDoc(doc) }
        guard let rootNode = xmlDocGetRootElement(doc) else { return nil }
        return convertNode(rootNode)
    }

    private static func convertNode(_ node: xmlNodePtr) -> Element {
        let name = String(cString: node.pointee.name).lowercased()
        var attributes: [String: String] = [:]
        var attr = node.pointee.properties
        while let a = attr {
            let key = String(cString: a.pointee.name).lowercased()
            if let value = xmlGetProp(node, a.pointee.name) {
                attributes[key] = String(cString: value)
                xmlFree(value)
            }
            attr = a.pointee.next
        }
        let element = Element(name: name, attributes: attributes)
        var child = node.pointee.children
        while let c = child {
            switch c.pointee.type {
            case XML_ELEMENT_NODE:
                element.children.append(.element(convertNode(c)))
            case XML_TEXT_NODE, XML_CDATA_SECTION_NODE:
                if let content = xmlNodeGetContent(c) {
                    element.children.append(.text(String(cString: content)))
                    xmlFree(content)
                }
            default:
                break
            }
            child = c.pointee.next
        }
        return element
    }

    /// `<body>`, oder das einzige `<main>`/`<article>` darin.
    static func contentRoot(_ root: Element) -> Element {
        let body = root.name == "body" ? root : (root.elements(named: ["body"]).first ?? root)
        for name in ["main", "article"] {
            let found = body.elements(named: [name])
            if found.count == 1 { return found[0] }
        }
        return body
    }

    // MARK: - Umsetzung

    static let skipped: Set<String> = [
        "head", "script", "style", "noscript", "template", "nav", "svg", "math", "iframe", "object",
        "embed", "canvas", "button", "select", "textarea", "link", "meta", "title", "map", "dialog",
    ]

    static let blockElements: Set<String> = [
        "address", "article", "aside", "blockquote", "center", "details", "dialog", "dd", "div", "dl", "dt",
        "fieldset", "figcaption", "figure", "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6", "header",
        "hgroup", "hr", "li", "main", "ol", "p", "pre", "section", "summary", "table", "ul", "tbody",
        "thead", "tfoot", "tr", "td", "th", "caption", "body", "html", "body",
    ]

    /// Markiert harte Zeilenumbrüche, bis Leerraum zusammengefasst ist.
    static let lineBreak: Character = "\u{E002}"

    struct Renderer {
        // MARK: Blöcke

        func blocks(_ nodes: [Node]) -> [String] {
            var result: [String] = []
            var inlineRun: [Node] = []

            func flush() {
                let text = paragraph(inline(inlineRun))
                if !text.isEmpty { result.append(text) }
                inlineRun = []
            }

            for node in nodes {
                if case .element(let e) = node, HTMLToMarkdown.blockElements.contains(e.name) || HTMLToMarkdown.skipped.contains(e.name) {
                    flush()
                    if !HTMLToMarkdown.skipped.contains(e.name) {
                        result.append(contentsOf: block(e))
                    }
                } else {
                    inlineRun.append(node)
                }
            }
            flush()
            return result.filter { !$0.isEmpty }
        }

        func block(_ e: Element) -> [String] {
            switch e.name {
            case "p":
                let text = paragraph(inline(e.children))
                return text.isEmpty ? [] : [text]
            case "h1", "h2", "h3", "h4", "h5", "h6":
                let level = Int(String(e.name.last!)) ?? 1
                let text = paragraph(inline(e.children)).replacingOccurrences(of: "  \n", with: " ")
                return text.isEmpty ? [] : [String(repeating: "#", count: level) + " " + text]
            case "blockquote":
                let inner = blocks(e.children).joined(separator: "\n\n")
                guard !inner.isEmpty else { return [] }
                return [inner.components(separatedBy: "\n").map { $0.isEmpty ? ">" : "> " + $0 }.joined(separator: "\n")]
            case "pre":
                return [codeBlock(e)]
            case "ul", "ol":
                let text = list(e)
                return text.isEmpty ? [] : [text]
            case "hr":
                return ["---"]
            case "table":
                return table(e)
            case "dt":
                let text = paragraph(inline(e.children))
                return text.isEmpty ? [] : ["**\(text)**"]
            case "figcaption", "caption":
                let text = paragraph(inline(e.children))
                return text.isEmpty ? [] : ["*\(text)*"]
            case "summary":
                let text = paragraph(inline(e.children))
                return text.isEmpty ? [] : ["**\(text)**"]
            default:
                return blocks(e.children)
            }
        }

        func codeBlock(_ pre: Element) -> String {
            var code = pre.textContent
            if code.hasPrefix("\n") { code.removeFirst() }
            while code.hasSuffix("\n") { code.removeLast() }
            let codeElement = pre.children.compactMap { node -> Element? in
                if case .element(let e) = node, e.name == "code" { return e }
                return nil
            }.first
            let language = languageName(codeElement?.attributes["class"]) ?? languageName(pre.attributes["class"])
                ?? codeElement?.attributes["data-lang"] ?? pre.attributes["data-lang"] ?? ""
            var fence = "```"
            while code.contains(fence) { fence += "`" }
            return fence + language + "\n" + code + "\n" + fence
        }

        func languageName(_ cls: String?) -> String? {
            guard let cls else { return nil }
            for part in cls.split(separator: " ") {
                for prefix in ["language-", "lang-", "highlight-source-"] where part.hasPrefix(prefix) {
                    return String(part.dropFirst(prefix.count))
                }
            }
            return nil
        }

        func list(_ e: Element) -> String {
            let ordered = e.name == "ol"
            var number = Int(e.attributes["start"] ?? "") ?? 1
            let items = e.children.compactMap { node -> Element? in
                if case .element(let child) = node, child.name == "li" { return child }
                return nil
            }
            let loose = items.contains { item in
                item.children.contains { if case .element(let c) = $0 { return c.name == "p" } else { return false } }
            }
            var rendered: [String] = []
            for item in items {
                let marker = ordered ? "\(number). " : "- "
                number += 1
                var parts = blocks(item.children)
                if parts.isEmpty { parts = [""] }
                let body = parts.joined(separator: loose ? "\n\n" : "\n")
                let indent = String(repeating: " ", count: marker.count)
                let lines = body.components(separatedBy: "\n")
                var text = marker + lines[0]
                for line in lines.dropFirst() {
                    text += "\n" + (line.isEmpty ? "" : indent + line)
                }
                rendered.append(text)
            }
            return rendered.joined(separator: loose ? "\n\n" : "\n")
        }

        func table(_ e: Element) -> [String] {
            var result: [String] = []
            if let caption = e.elements(named: ["caption"]).first {
                let text = paragraph(inline(caption.children))
                if !text.isEmpty { result.append("*\(text)*") }
            }
            // Nur Zeilen dieser Tabelle, nicht verschachtelter Tabellen.
            func rows(of element: Element) -> [Element] {
                var found: [Element] = []
                for case .element(let child) in element.children {
                    if child.name == "tr" { found.append(child) }
                    else if ["thead", "tbody", "tfoot"].contains(child.name) { found.append(contentsOf: rows(of: child)) }
                }
                return found
            }
            let trs = rows(of: e)
            guard !trs.isEmpty else { return result }

            struct Cell { var text: String; var header: Bool; var align: String }
            let grid: [[Cell]] = trs.map { tr in
                tr.children.compactMap { node -> Cell? in
                    guard case .element(let cell) = node, cell.name == "td" || cell.name == "th" else { return nil }
                    let text = paragraph(inline(cell.children))
                        .replacingOccurrences(of: "  \n", with: "<br>")
                        .replacingOccurrences(of: "\n", with: " ")
                        .replacingOccurrences(of: "|", with: "\\|")
                    return Cell(text: text, header: cell.name == "th", align: alignment(cell))
                }
            }.filter { !$0.isEmpty }
            guard !grid.isEmpty else { return result }

            let columns = grid.map(\.count).max() ?? 0
            let rowsPadded = grid.map { $0 + Array(repeating: Cell(text: "", header: false, align: ""), count: columns - $0.count) }
            let header = rowsPadded[0]
            let body = Array(rowsPadded.dropFirst())
            let widths = (0..<columns).map { col in max(3, rowsPadded.map { $0[col].text.count }.max() ?? 3) }
            func line(_ cells: [Cell]) -> String {
                "| " + cells.enumerated().map { i, c in c.text.padding(toLength: max(widths[i], c.text.count), withPad: " ", startingAt: 0) }
                    .joined(separator: " | ") + " |"
            }
            let separator = "| " + (0..<columns).map { col -> String in
                let w = widths[col]
                switch header[col].align {
                case "center": return ":" + String(repeating: "-", count: w - 2) + ":"
                case "right": return String(repeating: "-", count: w - 1) + ":"
                case "left": return ":" + String(repeating: "-", count: w - 1)
                default: return String(repeating: "-", count: w)
                }
            }.joined(separator: " | ") + " |"
            result.append(([line(header), separator] + body.map(line)).joined(separator: "\n"))
            return result
        }

        func alignment(_ cell: Element) -> String {
            if let a = cell.attributes["align"]?.lowercased(), ["left", "center", "right"].contains(a) { return a }
            if let style = cell.attributes["style"]?.lowercased().replacingOccurrences(of: " ", with: ""),
               let range = style.range(of: "text-align:") {
                let value = style[range.upperBound...].prefix(while: { $0.isLetter })
                if ["left", "center", "right"].contains(String(value)) { return String(value) }
            }
            return ""
        }

        // MARK: Inline

        func inline(_ nodes: [Node]) -> String {
            nodes.map { node -> String in
                switch node {
                case .text(let t):
                    return escape(collapse(t))
                case .element(let e):
                    return inlineElement(e)
                }
            }.joined()
        }

        func inlineElement(_ e: Element) -> String {
            switch e.name {
            case _ where HTMLToMarkdown.skipped.contains(e.name):
                return ""
            case "br":
                return String(HTMLToMarkdown.lineBreak)
            case "strong", "b":
                return wrap(inline(e.children), "**")
            case "em", "i", "cite", "dfn", "var":
                return wrap(inline(e.children), "*")
            case "del", "s", "strike":
                return wrap(inline(e.children), "~~")
            case "code", "tt", "samp":
                return codeSpan(e.textContent)
            case "kbd", "sup", "sub", "mark", "ins", "u":
                let inner = inline(e.children)
                return inner.trimmingCharacters(in: .whitespaces).isEmpty ? inner : "<\(e.name)>\(inner)</\(e.name)>"
            case "a":
                return link(e)
            case "img":
                return image(e)
            case "input":
                guard e.attributes["type"]?.lowercased() == "checkbox" else { return "" }
                return e.attributes["checked"] != nil ? "[x] " : "[ ] "
            case "q":
                return "„" + inline(e.children) + "“"
            default:
                // Unbekannte und Blockelemente im Fließtext: Inhalt übernehmen.
                let inner = inline(e.children)
                return HTMLToMarkdown.blockElements.contains(e.name) ? " " + inner + " " : inner
            }
        }

        func link(_ e: Element) -> String {
            let text = inline(e.children)
            guard let href = e.attributes["href"]?.trimmingCharacters(in: .whitespaces), !href.isEmpty,
                  !href.lowercased().hasPrefix("javascript:") else { return text }
            let label = collapse(text).trimmingCharacters(in: .whitespaces)
            if label.isEmpty { return "" }
            if label == href || "mailto:" + label == href {
                return "<\(href)>"
            }
            let title = e.attributes["title"].map { " \"\($0.replacingOccurrences(of: "\"", with: "\\\""))\"" } ?? ""
            return "[\(label)](\(destination(href))\(title))"
        }

        func image(_ e: Element) -> String {
            guard let src = e.attributes["src"], !src.isEmpty else { return "" }
            let alt = (e.attributes["alt"] ?? "").replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
            let title = e.attributes["title"].map { " \"\($0.replacingOccurrences(of: "\"", with: "\\\""))\"" } ?? ""
            return "![\(alt)](\(destination(src))\(title))"
        }

        func destination(_ url: String) -> String {
            url.contains(" ") || url.contains("(") || url.contains(")") ? "<\(url)>" : url
        }

        func codeSpan(_ raw: String) -> String {
            let code = raw.replacingOccurrences(of: "\n", with: " ")
            guard !code.isEmpty else { return "" }
            var fence = "`"
            while code.contains(fence) { fence += "`" }
            let pad = code.hasPrefix("`") || code.hasSuffix("`") ? " " : ""
            return fence + pad + code + pad + fence
        }

        /// Hervorhebung um den Inhalt legen, Leerraum am Rand nach außen ziehen.
        func wrap(_ inner: String, _ marker: String) -> String {
            let leading = inner.prefix(while: { $0 == " " })
            let trailing = String(inner.reversed().prefix(while: { $0 == " " }))
            let core = inner.trimmingCharacters(in: .whitespaces)
            guard !core.isEmpty else { return inner }
            return leading + marker + core + marker + trailing
        }

        func collapse(_ text: String) -> String {
            var result = ""
            var lastWasSpace = false
            for ch in text {
                if ch == " " || ch == "\n" || ch == "\t" || ch == "\r" || ch == "\u{0C}" || ch == "\u{A0}" {
                    if !lastWasSpace { result.append(" ") }
                    lastWasSpace = true
                } else {
                    result.append(ch)
                    lastWasSpace = false
                }
            }
            return result
        }

        /// Maskiert Zeichen, die in Markdown sonst Bedeutung hätten.
        func escape(_ text: String) -> String {
            var out = ""
            let chars = Array(text)
            for (i, ch) in chars.enumerated() {
                switch ch {
                case "\\", "*", "`", "[", "]":
                    out.append("\\")
                case "_":
                    // Nur an Wortgrenzen; snake_case bleibt lesbar.
                    let before = i > 0 ? chars[i - 1] : " "
                    let after = i + 1 < chars.count ? chars[i + 1] : " "
                    if !(before.isLetter || before.isNumber) || !(after.isLetter || after.isNumber) { out.append("\\") }
                case "<":
                    if i + 1 < chars.count, chars[i + 1].isLetter || chars[i + 1] == "/" || chars[i + 1] == "!" { out.append("\\") }
                default:
                    break
                }
                out.append(ch)
            }
            return out
        }

        /// Absatz fertigstellen: Leerraum zusammenfassen, Zeilenanfänge entschärfen,
        /// harte Umbrüche einsetzen.
        func paragraph(_ text: String) -> String {
            let lines = collapse(text)
                .split(separator: HTMLToMarkdown.lineBreak, omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            var cleaned = lines
            while let last = cleaned.last, last.isEmpty { cleaned.removeLast() }
            while let first = cleaned.first, first.isEmpty { cleaned.removeFirst() }
            return cleaned.map(escapeLineStart).joined(separator: "  \n")
        }

        private static let lineStartPattern = try! NSRegularExpression(pattern: #"^(#{1,6}(?=\s|$)|>|[-+](?=\s)|\d+(?=[.)]\s)|={3,}$|-{3,}$)"#)

        func escapeLineStart(_ line: String) -> String {
            guard let m = Self.lineStartPattern.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) else {
                return line
            }
            let matched = (line as NSString).substring(with: m.range)
            if let first = matched.first, first.isNumber {
                // "1. " → "1\. "
                let ns = line as NSString
                return ns.substring(to: m.range.length) + "\\" + ns.substring(from: m.range.length)
            }
            return "\\" + line
        }
    }
}
