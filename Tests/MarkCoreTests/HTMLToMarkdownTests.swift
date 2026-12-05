import Testing
@testable import MarkCore

@Suite struct HTMLToMarkdownTests {
    private func md(_ html: String) -> String {
        HTMLToMarkdown.convert(html).trimmingCharacters(in: .newlines)
    }

    @Test func headingsAndParagraphs() {
        #expect(md("<h1>Titel &amp; mehr</h1><p>Erster   Absatz\nmit Umbruch.</p><h3>Drei</h3>")
            == "# Titel & mehr\n\nErster Absatz mit Umbruch.\n\n### Drei")
    }

    @Test func inlineFormatting() {
        #expect(md("<p><b>fett</b>, <em>kursiv</em>, <del>weg</del>, <code>a*b</code></p>")
            == "**fett**, *kursiv*, ~~weg~~, `a*b`")
    }

    @Test func whitespaceMovesOutsideEmphasis() {
        #expect(md("<p>ein<strong> starkes </strong>Wort</p>") == "ein **starkes** Wort")
    }

    @Test func links() {
        #expect(md(#"<p><a href="https://a.de" title="Titel">Seite</a> und <a href="https://b.de">https://b.de</a></p>"#)
            == #"[Seite](https://a.de "Titel") und <https://b.de>"#)
    }

    @Test func javascriptLinksBecomeText() {
        #expect(md(#"<p><a href="javascript:void(0)">Klick</a></p>"#) == "Klick")
    }

    @Test func images() {
        #expect(md(#"<p><img src="bild.png" alt="Ein Bild"> <a href="/x"><img src="i.png" alt="i"></a></p>"#)
            == "![Ein Bild](bild.png) [![i](i.png)](/x)")
    }

    @Test func nestedLists() {
        #expect(md("<ul><li>eins</li><li>zwei<ul><li>tief</li></ul></li></ul><ol start=\"3\"><li>a<li>b</ol>")
            == "- eins\n- zwei\n  - tief\n\n3. a\n4. b")
    }

    @Test func looseListWithParagraphs() {
        #expect(md("<ul><li><p>A</p><p>mehr</p></li><li><p>B</p></li></ul>") == "- A\n\n  mehr\n\n- B")
    }

    @Test func taskListCheckboxes() {
        #expect(md(#"<ul><li><input type="checkbox" checked> erledigt</li><li><input type="checkbox"> offen</li></ul>"#)
            == "- [x] erledigt\n- [ ] offen")
    }

    @Test func blockquote() {
        #expect(md("<blockquote><p>Zitat</p><p>zwei</p></blockquote>") == "> Zitat\n>\n> zwei")
    }

    @Test func codeBlockWithLanguage() {
        #expect(md("<pre><code class=\"language-swift\">let a = 1\n  if a &lt; 2 {}\n</code></pre>")
            == "```swift\nlet a = 1\n  if a < 2 {}\n```")
    }

    // Code-Review, Befund 4: Emoji in Zellen wurden abgeschnitten.
    @Test func tableCellsKeepUnicodeText() {
        let html = "<table><tr><th>Ort</th><th>Info</th></tr><tr><td>📍Berlin</td><td>Café 👩‍👩‍👧</td></tr></table>"
        #expect(md(html) == "| Ort     | Info   |\n| ------- | ------ |\n| 📍Berlin | Café 👩‍👩‍👧 |")
    }

    // Befund 5: Leerzeilen in Codeblöcken blieben nicht erhalten.
    @Test func preKeepsBlankLines() {
        #expect(md("<pre><code>A\n\n\nB</code></pre><p>x</p>") == "```\nA\n\n\nB\n```\n\nx")
    }

    @Test func tables() {
        let html = """
        <table><thead><tr><th>Name</th><th style="text-align: right">Preis</th></tr></thead>
        <tbody><tr><td>Apfel</td><td>1 | 2</td></tr></tbody></table>
        """
        #expect(md(html) == "| Name  | Preis  |\n| ----- | -----: |\n| Apfel | 1 \\| 2 |")
    }

    @Test func lineBreaks() {
        #expect(md("<p>eins<br>zwei<br/>drei</p>") == "eins  \nzwei  \ndrei")
    }

    @Test func escapesMarkdownCharacters() {
        #expect(md("<p>2 * 3 = [6] und snake_case</p>") == "2 \\* 3 = \\[6\\] und snake_case")
        #expect(md("<p># kein Titel</p><p>1. keine Liste</p>") == "\\# kein Titel\n\n1\\. keine Liste")
    }

    @Test func skipsScriptsStylesAndNavigation() {
        let html = "<html><head><title>T</title><style>p{}</style></head><body><nav>Menü</nav><script>x()</script><p>Inhalt</p></body></html>"
        #expect(md(html) == "Inhalt")
    }

    @Test func prefersMainContent() {
        let html = "<body><header>Kopf</header><main><h2>Haupt</h2><p>Text</p></main><footer>Fuß</footer></body>"
        #expect(md(html) == "## Haupt\n\nText")
    }

    @Test func toleratesBrokenHTML() {
        #expect(md("<p>offen <b>fett <i>beides</b> rest<p>zweiter") .hasPrefix("offen **fett *beides***"))
        #expect(md("<p>offen <b>fett <i>beides</b> rest<p>zweiter").hasSuffix("zweiter"))
    }

    @Test func htmlEntitiesAndNbsp() {
        #expect(md("<p>a&nbsp;&nbsp;b &lt;c&gt; &auml;</p>") == "a b \\<c> ä")
    }

    @Test func keepsInlineHTMLWithoutMarkdownEquivalent() {
        #expect(md("<p>H<sub>2</sub>O und <kbd>⌘</kbd></p>") == "H<sub>2</sub>O und <kbd>⌘</kbd>")
    }

    @Test func roundTripThroughRenderer() {
        let markdown = "# Titel\n\nText mit **fett** und [Link](https://a.de).\n\n- eins\n- zwei\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n"
        let html = MarkdownRenderer.render(markdown, sourcePositions: false).html
        let back = HTMLToMarkdown.convert(html)
        #expect(MarkdownRenderer.render(back, sourcePositions: false).html == html)
    }
}
