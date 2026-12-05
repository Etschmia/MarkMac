import Testing
@testable import MarkCore

@Suite struct MarkdownRendererTests {
    private func html(_ md: String) -> String {
        MarkdownRenderer.render(md, sourcePositions: false).html
    }

    @Test func basicInline() {
        #expect(html("Ein *kursiv* und **fett**.") == "<p>Ein <em>kursiv</em> und <strong>fett</strong>.</p>\n")
    }

    @Test func tables() {
        let out = html("| A | B |\n|---|--:|\n| 1 | 2 |\n")
        #expect(out.contains("<table>"))
        #expect(out.contains("<th>A</th>"))
        #expect(out.contains("<td align=\"right\">2</td>"))
    }

    @Test func strikethroughAndTasklist() {
        let out = html("- [x] erledigt\n- [ ] offen ~~weg~~\n")
        #expect(out.contains("<del>weg</del>"))
        #expect(out.contains("type=\"checkbox\" checked=\"\" disabled=\"\""))
        #expect(out.contains("<input type=\"checkbox\" disabled=\"\" />"))
    }

    @Test func footnotes() {
        let out = html("Text[^1].\n\n[^1]: Die Fußnote.\n")
        #expect(out.contains("class=\"footnotes\""))
        #expect(out.contains("Die Fußnote."))
        #expect(out.contains("href=\"#fn-1\""))
    }

    @Test func autolinks() {
        #expect(html("Siehe https://example.org dazu").contains("<a href=\"https://example.org\">"))
    }

    @Test func codeBlockLanguageClass() {
        #expect(html("```swift\nlet a = 1\n```\n").contains("<pre><code class=\"language-swift\">"))
    }

    @Test func dangerousTagsAreFiltered() {
        let out = html("<script>alert(1)</script>\n\n<details><summary>Mehr</summary>ok</details>\n")
        #expect(!out.contains("<script>"))
        #expect(out.contains("&lt;script>"))
        #expect(out.contains("<details>"))
    }

    @Test func sourcePositions() {
        let out = MarkdownRenderer.render("# Titel\n\nAbsatz\n").html
        #expect(out.contains("<h1 data-sourcepos=\"1:1-1:7\">"))
        #expect(out.contains("<p data-sourcepos=\"3:1-3:6\">"))
    }

    @Test func detectsMermaidAndCode() {
        let plain = MarkdownRenderer.render("Nur Text\n\n```\nohne Sprache\n```\n")
        #expect(!plain.containsMermaid)
        #expect(!plain.containsHighlightableCode)

        let both = MarkdownRenderer.render("```mermaid\ngraph TD; A-->B\n```\n\n```js\nx()\n```\n")
        #expect(both.containsMermaid)
        #expect(both.containsHighlightableCode)
    }

    @Test func handlesUnicode() {
        #expect(html("Grüße 👋🏽 aus Köln") == "<p>Grüße 👋🏽 aus Köln</p>\n")
    }
}

@Suite struct LineIndexTests {
    @Test func mapsOffsetsToLines() {
        let index = LineIndex("ab\ncd\n\nef")
        #expect(index.lineCount == 4)
        #expect(index.line(at: 0) == 1)
        #expect(index.line(at: 2) == 1)
        #expect(index.line(at: 3) == 2)
        #expect(index.line(at: 6) == 3)
        #expect(index.line(at: 7) == 4)
        #expect(index.line(at: 999) == 4)
        #expect(index.offset(ofLine: 2) == 3)
        #expect(index.offset(ofLine: 4) == 7)
        #expect(index.offset(ofLine: 99) == 7)
    }

    @Test func countsUTF16() {
        let index = LineIndex("👋\nx")
        #expect(index.offset(ofLine: 2) == 3)
    }
}
