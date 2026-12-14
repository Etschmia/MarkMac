import Foundation
import Testing
@testable import MarkCore

@Suite("Quelltext-Hervorhebung")
struct CodeSyntaxTests {
    /// Text der Tokens einer Art, in Reihenfolge.
    private func found(_ kind: CodeSyntax.Kind, _ text: String, _ file: String) -> [String] {
        guard let language = CodeLanguage.named(forFile: file) else { return ["(keine Sprache)"] }
        let ns = text as NSString
        return CodeSyntax.tokens(in: ns, language: language).filter { $0.kind == kind }.map { ns.substring(with: $0.range) }
    }

    @Test func sql() {
        let text = "-- Kunden\nSELECT name, COUNT(*) FROM kunden k\nWHERE ort = 'O''Hara' AND k.group > 10; /* Ende */"
        #expect(found(.keyword, text, "a.sql") == ["SELECT", "FROM", "WHERE", "AND"])
        #expect(found(.comment, text, "a.sql") == ["-- Kunden", "/* Ende */"])
        #expect(found(.string, text, "a.sql").joined() == "'O''Hara'")
        #expect(found(.number, text, "a.sql") == ["10"])
    }

    @Test func shell() {
        let text = """
        #!/bin/bash
        # Kommentar
        cd "$(dirname "$0")"   # Rest
        if [[ ${#ARGS[@]} -gt 0 ]]; then apt-get --for it's; fi
        echo $HOME do.sh if=/dev/zero
        """
        #expect(found(.keyword, text, "x.sh") == ["if", "then", "fi"])
        #expect(found(.comment, text, "x.sh") == ["#!/bin/bash", "# Kommentar", "# Rest"])
        #expect(found(.string, text, "x.sh") == ["\"$(dirname \"$0\")\""])
        #expect(found(.variable, text, "x.sh") == ["$0", "${#ARGS[@]}", "$HOME"])
    }

    @Test func shellHeredoc() {
        let text = "cat <<'EOF' > x\nif then\nEOF\nfi\necho $((1 << 2))\n"
        #expect(found(.string, text, "x.sh") == ["<<'EOF'", "if then\nEOF"])
        #expect(found(.keyword, text, "x.sh") == ["fi"])
        // Ohne Ende bleibt der Rest normal.
        #expect(found(.keyword, "cat <<EOF\nif\n", "x.sh") == ["if"])
    }

    @Test func typescript() {
        let text = """
        import { A } from "./a";
        const re = /['"`]\\/x/g, half = a / b / 2;
        const s: string = `x ${f(`y ${1}`)} z`;
        @Component() class Foo extends Bar { x = obj.default; }
        """
        #expect(found(.keyword, text, "a.ts") == ["import", "from", "const", "const", "class", "extends"])
        #expect(found(.string, text, "a.ts") == ["\"./a\"", "/['\"`]\\/x/g", "`x ${f(`y ${1}`)} z`"])
        #expect(found(.type, text, "a.ts") == ["A", "string", "Foo", "Bar"])
        #expect(found(.key, text, "a.ts") == ["@Component"])
    }

    @Test func jsxIsNoRegex() {
        #expect(found(.string, "<b>x</b><i>y</i><br /> /", "a.tsx") == [])
    }

    @Test func jsonKeys() {
        let text = #"{ "a": "b", "n": -1.5e3, "ok": true }"#
        #expect(found(.key, text, "a.json") == ["\"a\"", "\"n\"", "\"ok\""])
        #expect(found(.string, text, "a.json") == ["\"b\""])
        #expect(found(.constant, text, "a.json") == ["true"])
        #expect(found(.number, text, "a.json") == ["1.5e3"])
    }

    @Test func yaml() {
        let text = """
        name: CI # Bau
        on: [push]
        jobs:
          - run: |
              if: nicht # gefärbt
            port: 8080
          - uses: "a/b@v1"
        url: https://x.de/#a
        """
        #expect(found(.key, text, "a.yml") == ["name", "on", "jobs", "run", "port", "uses", "url"])
        #expect(found(.comment, text, "a.yml") == ["# Bau"])
        #expect(found(.number, text, "a.yml") == ["8080"])
        #expect(found(.string, text, "a.yml") == ["\"a/b@v1\""])
    }

    @Test func ini() {
        let text = "; alt\n[server.main]\nport = 80 # x\nname=\"a=b\"\nan = true\n*.log\n"
        #expect(found(.keyword, text, "a.toml") == ["[server.main]"])
        #expect(found(.key, text, "a.toml") == ["port", "name", "an"])
        #expect(found(.comment, text, "a.toml") == ["; alt", "# x"])
        #expect(found(.constant, text, "a.toml") == ["true"])
    }

    @Test func xml() {
        let text = "<?xml version=\"1.0\"?><a b=\"c\"><!-- <x> -->T&amp;T</a>"
        #expect(found(.keyword, text, "a.xml") == ["a", "a"])
        #expect(found(.key, text, "a.xml") == ["b"])
        #expect(found(.string, text, "a.xml") == ["\"c\""])
        #expect(found(.comment, text, "a.xml") == ["<?xml version=\"1.0\"?>", "<!-- <x> -->"])
    }

    @Test func css() {
        let text = "a:hover { color: #FFF; margin: 1.5em; background: url(https://x.de) }\n@media print { .b { top: 0 } }"
        #expect(found(.key, text, "a.css") == ["color", "margin", "background", "top"])
        #expect(found(.number, text, "a.css") == ["#FFF", "1.5em", "0"])
        #expect(found(.keyword, text, "a.css") == ["@media"])
        #expect(found(.comment, text, "a.scss") == [])
    }

    @Test func swiftAndRust() {
        let swift = "/* a /* b */ c */ let s = \"x \\(f(\"y\")) z\" // k\n#if DEBUG\n@State var x: Int?"
        #expect(found(.comment, swift, "a.swift") == ["/* a /* b */ c */", "// k"])
        #expect(found(.string, swift, "a.swift") == ["\"x \\(f(\"y\")) z\""])
        #expect(found(.keyword, swift, "a.swift") == ["let", "#if", "var"])
        let rust = "fn f<'a, 'b>(x: &'a str) -> char { '\\n' }"
        #expect(found(.string, rust, "a.rs") == ["'\\n'"])
    }

    @Test func makefileAndDiff() {
        let make = "CC := gcc\nall: main.o\n\t$(CC) -o x $@\n"
        #expect(found(.key, make, "Makefile") == ["all"])
        #expect(found(.variable, make, "Makefile") == ["$(CC)", "$@"])
        #expect(found(.key, "all: main.o\nx: y", "Makefile") == ["all", "x"])
        #expect(found(.key, "A := 1", "Makefile") == [])
        let diff = "--- a\n+++ b\n@@ -1 +1 @@\n-alt\n+neu\n"
        #expect(found(.inserted, diff, "x.diff") == ["+neu"])
        #expect(found(.deleted, diff, "x.diff") == ["-alt"])
    }

    /// Unvollständige und sinnlose Eingaben dürfen weder abstürzen noch hängen.
    @Test func robustAgainstGarbage() {
        let pieces = ["\"", "'", "`", "${", "$(", "/*", "<<EOF\n", "\\", "#", "<", "[", "{", "}", "\r\n", "😀", "-", ":", "|\n", "@", "/", "0x", "é", " "]
        var seed: UInt64 = 42
        for file in ["a.sh", "a.ts", "a.py", "a.rb", "a.php", "a.swift", "a.rs", "a.yml", "a.toml", "a.xml", "a.scss", "a.diff", "a.lua", "Makefile", "a.ps1", "a.sql"] {
            let language = CodeLanguage.named(forFile: file)!
            for length in [0, 1, 2, 5, 40, 2000] {
                var text = ""
                for _ in 0..<length {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    text += pieces[Int(seed >> 33) % pieces.count]
                }
                let ns = text as NSString
                for token in CodeSyntax.tokens(in: ns, language: language) {
                    #expect(token.range.length > 0 && NSMaxRange(token.range) <= ns.length)
                }
            }
        }
    }

    @Test func nestedAndOpenBrackets() {
        #expect(found(.variable, "echo ${a:-${b}} ${ ${c} }\n}", "x.sh") == ["${a:-${b}}", "${ ${c} }"])
        #expect(found(.variable, "echo ${ ${c}\n}", "x.sh") == ["${c}"])
        #expect(found(.variable, "a: $(x ${y}) ${z $(w)", "Makefile") == ["$(x ${y})", "$(w)"])
    }

    /// Kaputte Zeilen dürfen den Editor nicht ausbremsen. Quadratisch dauerte das hier Minuten.
    @Test func staysLinear() {
        for (file, piece) in [("a.sh", "${"), ("a.sh", "\"${"), ("Makefile", "${$("), ("a.ts", "/["), ("a.ts", "`${"), ("a.php", "${")] {
            let language = CodeLanguage.named(forFile: file)!
            let text = String(repeating: piece, count: 60_000) as NSString
            let time = ContinuousClock().measure { _ = CodeSyntax.tokens(in: text, language: language) }
            #expect(time < .seconds(5), "\(file) \(piece): \(time)")
        }
    }

    @Test func changedRangeFollowsBlockComment() {
        let language = CodeLanguage.named(forFile: "a.ts")!
        let before = "let a = 1;\nlet b = 2; */\nlet c = 3;\n" as NSString
        let after = "let a = 1;\n/*let b = 2; */\nlet c = 3;\n" as NSString
        let old = CodeSyntax.tokens(in: before, language: language)
        let new = CodeSyntax.tokens(in: after, language: language)
        let range = CodeSyntax.changedRange(old: old, new: new, edited: NSRange(location: 11, length: 2), delta: 2)
        #expect(after.substring(with: range) == "/*let b = 2; */")
        // Nichts geändert: nur die Bearbeitung selbst.
        let same = CodeSyntax.changedRange(old: new, new: new, edited: NSRange(location: 3, length: 0), delta: 0)
        #expect(same == NSRange(location: 3, length: 0))
    }
}

@Suite("Art des Dokuments")
struct DocumentKindTests {
    private func language(_ file: String, _ text: String = "") -> String? {
        if case .code(let language) = DocumentKind.detect(fileName: file, text: text) { return language.name }
        return nil
    }

    @Test func byName() {
        #expect(DocumentKind.detect(fileName: "README.MD", text: "") == .markdown)
        #expect(language("build.sh") == "bash")
        #expect(language("Abfrage.SQL") == "sql")
        #expect(language("app.ts") == "typescript")
        #expect(language("Makefile") == "makefile")
        #expect(language(".gitignore") == "ini")
        #expect(language("Dockerfile.prod") == "dockerfile")
    }

    @Test func byContent() {
        #expect(language("skript", "#!/usr/bin/env -S python3 -u\nprint(1)") == "python")
        #expect(language("skript", "#!/bin/zsh -e\n") == "bash")
        #expect(language("daten", "[1, 2, {\"a\": null}]") == "json")
        #expect(language("notiz.txt", "[kein JSON]") == nil)
        #expect(language("notiz.txt", "<?xml version=\"1.0\"?><a/>") == "xml")
    }

    @Test func plainText() {
        for text in [
            "",
            "Hallo Welt.\n\nMit freundlichen Grüßen\nT.",
            "Einkauf:\n- Milch\n- Brot\n\n1. Punkt\n2. Punkt",
            "# Pfad zur Datei\npfad /tmp\n# Anzahl\nanzahl 3\n",
            "2026-12-14 12:00:01 [INFO] start (pid 12)\n2026-12-14 12:00:02 [WARN] x * y * z\n",
            "Siehe Abschnitt [3](a) und a_b_c.",
        ] {
            #expect(DocumentKind.detect(fileName: "a.txt", text: text) == .plain, "\(text)")
        }
    }

    @Test func links() {
        for text in [
            "[a](https://x.de)", "![Bild](bild.png)", "x [a [b](./c) d", "[a](../x/y.md \"Titel\")", "[a](#anker)",
            "[x] [a](mailto:a@b.de)", "[a](kein ziel) [b](ordner/)", "[ä](größe.md)",
        ] { #expect(DocumentKind.containsLink(text), "\(text)") }
        for text in ["[](https://x.de)", "[a] (https://x.de)", "[a](b)", "[a](https://x.de", "[a](./x \"y)", "f[i](x)", "](./a)", "[a](", "[a](./x \""] {
            #expect(!DocumentKind.containsLink(text), "\(text)")
        }
    }

    @Test func detectionStaysLinear() {
        for piece in ["[", "[a](./", "[a](./ \"", "**a", "`a", "!["] {
            let text = String(repeating: piece, count: 100_000 / piece.count)
            let time = ContinuousClock().measure { _ = DocumentKind.detect(fileName: "a.log", text: text) }
            #expect(time < .seconds(3), "\(piece): \(time)")
        }
    }

    @Test func markdownInTextFile() {
        for text in [
            "# Titel\n\nText mit **fett** und `Code`.\n",
            "## A\n\nText\n\n## B\n\nText",
            "Siehe [Seite](https://example.com).",
            "| A | B |\r\n|---|---|\r\n| 1 | 2 |",
            "Aufgaben\n\n- [ ] eins\n- [x] zwei",
            "Text\n\n```\ncode\n```\n",
        ] {
            #expect(DocumentKind.detect(fileName: "a.txt", text: text) == .markdown, "\(text)")
        }
    }
}

@Suite("Textkodierung erhalten")
struct EncodingRoundTripTests {
    @Test func roundTrip() throws {
        let samples: [Data] = [
            Data("grüße\n".utf8),
            Data([0xEF, 0xBB, 0xBF]) + Data("ä".utf8),
            Data([0x67, 0x72, 0xFC, 0xDF, 0x65]),          // Windows-1252
            Data([0x61, 0x81, 0x8D]),                       // in Windows-1252 nicht belegt
            Data([0xFF, 0xFE, 0x41, 0x00, 0xE4, 0x00]),
            Data([0xFE, 0xFF, 0x00, 0x41, 0x00, 0xE4]),
            Data([0xFF, 0xFE, 0x00, 0x00, 0x41, 0x00, 0x00, 0x00, 0x00, 0xF6, 0x01, 0x00]), // UTF-32LE: A😀
            Data([0x00, 0x00, 0xFE, 0xFF, 0x00, 0x00, 0x00, 0x41]),
            // Ein zweites U+FEFF gehört zum Text.
            Data([0xEF, 0xBB, 0xBF, 0xEF, 0xBB, 0xBF, 0x41]),
            Data([0xFF, 0xFE, 0xFF, 0xFE, 0x41, 0x00]),
            Data([0xEF, 0xBB, 0xBF, 0x41, 0xFC]),           // Kennung, aber kein gültiges UTF-8
            Data(),
        ]
        for data in samples {
            let decoded = try #require(TextDecoding.decodePreservingEncoding(data))
            #expect(TextDecoding.encode(decoded.text, like: decoded) == data)
        }
    }

    @Test func utf32IsEditable() throws {
        let decoded = try #require(TextDecoding.decodePreservingEncoding(Data([0xFF, 0xFE, 0, 0, 0x41, 0, 0, 0])))
        #expect(decoded.text == "A")
        #expect(TextDecoding.encode("AB", like: decoded) == Data([0xFF, 0xFE, 0, 0, 0x41, 0, 0, 0, 0x42, 0, 0, 0]))
        // Auch der Lesepfad für Markdown.
        #expect(TextDecoding.decode(Data([0xFF, 0xFE, 0, 0, 0x41, 0, 0, 0])) == "A")
    }

    @Test func unrepresentable() throws {
        let latin = try #require(TextDecoding.decodePreservingEncoding(Data([0xFC])))
        #expect(TextDecoding.encode("ü😀", like: latin) == nil)
    }

    @Test func rejectsBinaryAndDamaged() {
        let samples: [Data] = [
            Data([0x89, 0x50, 0x00, 0x01]),
            Data(repeating: 0x41, count: 8192) + Data(repeating: 0, count: 10_000), // Text nur am Anfang
            Data([0xFF, 0xFE, 0x41, 0x00, 0x42]),             // UTF-16 mit halbem Zeichen
            Data([0xFF, 0xFE, 0x00, 0xD8, 0x41, 0x00]),       // einzelnes Surrogat
            Data([0xFF, 0xFE, 0x41, 0x00, 0x00, 0x00]),       // Nullzeichen in UTF-16
            Data([0xFF, 0xFE, 0, 0, 0x41, 0, 0]),             // UTF-32 mit halbem Zeichen
            Data([0xFF, 0xFE, 0, 0, 0, 0, 0x11, 0]),          // außerhalb von Unicode
        ]
        for data in samples { #expect(TextDecoding.decodePreservingEncoding(data) == nil, "\(Array(data.prefix(8)))") }
    }
}

@Suite("Vorschau von Textdateien")
struct TextPreviewTests {
    @Test func codeBecomesOneBlock() throws {
        let language = try #require(CodeLanguage.named(forFile: "a.sh"))
        let output = MarkdownRenderer.render("# kein Titel\necho \"<b>\" && x\n", as: .code(language))
        #expect(output.html.contains("<code class=\"language-bash\"># kein Titel\necho \"&lt;b&gt;\" &amp;&amp; x\n</code>"))
        #expect(output.html.contains("data-sourcepos=\"1:1-2:1\""))
        #expect(output.containsHighlightableCode)
    }

    @Test func plainTextIsLiteral() {
        let html = MarkdownRenderer.render("a   <img src=\"https://example.org/a.png\">\n  *b* &amp;\n", as: .plain).html
        #expect(html == "<div class=\"text-file\" data-sourcepos=\"1:1-2:1\">a   &lt;img src=\"https://example.org/a.png\"&gt;\n  *b* &amp;amp;\n</div>\n")
        #expect(MarkdownRenderer.render("", as: .plain).html.isEmpty)
    }

    @Test func lineEndingsCountAlike() throws {
        let language = try #require(CodeLanguage.named(forFile: "a.sh"))
        for kind in [DocumentKind.code(language), .plain] {
            let lf = MarkdownRenderer.render("a\nb\n", as: kind).html
            #expect(lf.contains("data-sourcepos=\"1:1-2:1\""))
            #expect(MarkdownRenderer.render("a\r\nb\r\n", as: kind).html == lf)
            #expect(MarkdownRenderer.render("a\r\nb", as: kind).html.contains("1:1-2:1"))
            #expect(MarkdownRenderer.render("\n", as: kind).html.contains("1:1-1:1"))
        }
    }
}
