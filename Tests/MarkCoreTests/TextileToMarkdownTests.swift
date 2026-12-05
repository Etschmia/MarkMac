import Testing
@testable import MarkCore

@Suite struct TextileBlockTests {
    private func md(_ t: String) -> String { TextileToMarkdown.convert(t) }

    @Test func headings() {
        #expect(md("h1. Titel\n\nh3(klasse#id). Unter") == "# Titel\n\n### Unter\n")
    }

    @Test func paragraphsWithHardBreaks() {
        #expect(md("Zeile eins\nZeile zwei\n\np. Neuer Absatz") == "Zeile eins  \nZeile zwei\n\nNeuer Absatz\n")
    }

    @Test func blockquote() {
        #expect(md("bq. Ein Zitat") == "> Ein Zitat\n")
    }

    @Test func extendedBlockquote() {
        #expect(md("bq.. Erster\n\nZweiter\n\np. Danach") == "> Erster\n>\n> Zweiter\n\nDanach\n")
    }

    @Test func codeBlocks() {
        #expect(md("bc. let a = *1*") == "```\nlet a = *1*\n```\n")
        #expect(md("bc(swift). print(1)") == "```swift\nprint(1)\n```\n")
    }

    @Test func extendedCodeBlockKeepsBlankLines() {
        #expect(md("bc.. a\n\nb\n\np. weiter") == "```\na\n\nb\n```\n\nweiter\n")
    }

    @Test func redminePreCode() {
        let input = "<pre><code class=\"ruby\">\nputs 1 &lt; 2\n</code></pre>"
        #expect(md(input) == "```ruby\nputs 1 < 2\n```\n")
    }

    @Test func nestedMixedLists() {
        let input = "* eins\n** tief\n* zwei\n\n# a\n## b\n# c"
        #expect(md(input) == "- eins\n  - tief\n- zwei\n\n1. a\n   1. b\n2. c\n")
    }

    @Test func tableWithHeaderAndAlignment() {
        let input = "|_. Name |_>. Preis |\n| Apfel | 1 |\n| Birne | 2 |"
        #expect(md(input) == "| Name  | Preis |\n| ----- | ----: |\n| Apfel | 1     |\n| Birne | 2     |\n")
    }

    @Test func tableWithoutHeaderUsesFirstRow() {
        #expect(md("|a|b|\n|c|d|") == "| a   | b   |\n| --- | --- |\n| c   | d   |\n")
    }

    @Test func footnotes() {
        #expect(md("Text[1] hier.\n\nfn1. Die Notiz.") == "Text[^1] hier.\n\n[^1]: Die Notiz.\n")
    }

    @Test func commentAndNotextile() {
        #expect(md("###. weg damit\n\nnotextile. <b>roh</b>") == "<b>roh</b>\n")
    }
}

@Suite struct TextileInlineTests {
    private func md(_ t: String) -> String {
        TextileToMarkdown.convert(t).trimmingCharacters(in: .newlines)
    }

    @Test func emphasis() {
        #expect(md("ein *starkes* und _betontes_ Wort") == "ein **starkes** und *betontes* Wort")
        #expect(md("**fett** und __kursiv__") == "**fett** und *kursiv*")
    }

    @Test func deletedInsertedSuperSub() {
        #expect(md("-weg- +neu+ x ^2^ und [~i~]") == "~~weg~~ <ins>neu</ins> x <sup>2</sup> und <sub>i</sub>")
    }

    @Test func hyphenatedWordsStay() {
        #expect(md("E-Mail und Grund-Satz-Frage") == "E-Mail und Grund-Satz-Frage")
    }

    @Test func snakeCaseStays() {
        #expect(md("eine_variable_hier") == "eine_variable_hier")
    }

    @Test func codeSpanProtectsContent() {
        #expect(md("nimm @*nicht* fett@ jetzt") == "nimm `*nicht* fett` jetzt")
    }

    @Test func links() {
        #expect(md("Siehe \"Beispiel\":https://example.org.") == "Siehe [Beispiel](https://example.org).")
        #expect(md("\"Text(Titel)\":https://a.de/x") == "[Text](https://a.de/x \"Titel\")")
        #expect(md("\"*fett* verlinkt\":https://a.de") == "[**fett** verlinkt](https://a.de)")
    }

    @Test func linkAliases() {
        #expect(md("Zu \"Mark\":mk gehen.\n\n[mk]https://github.com/x/mark") == "Zu [Mark](https://github.com/x/mark) gehen.")
    }

    @Test func images() {
        #expect(md("!bild.png!") == "![](bild.png)")
        #expect(md("!>bild.png(Alt Text)!") == "![Alt Text](bild.png)")
        #expect(md("!bild.png!:https://a.de") == "[![](bild.png)](https://a.de)")
    }

    @Test func spanAttributesAreRemoved() {
        #expect(md("%{color:red}rot% und *(warn)achtung*") == "rot und **achtung**")
    }

    @Test func citationAndGlyphs() {
        #expect(md("??Faust?? (c) 2026 -- gut") == "*Faust* © 2026 – gut")
    }

    @Test func listItemsGetInlineFormatting() {
        #expect(md("* *fett* hier\n* @code@") == "- **fett** hier\n- `code`")
    }

    // Befund 2 (Code-Review): Platzhalter des äußeren Aufrufs in einer Linkbeschriftung.
    @Test func nestedPlaceholdersInLinkLabel() {
        #expect(md("\"@code@ und *fett*\":https://a.de") == "[`code` und **fett**](https://a.de)")
        #expect(md("\"==roh== !b.png!\":https://a.de") == "[roh ![](b.png)](https://a.de)")
        #expect(md("@a@ @b@ \"@c@\":https://a.de") == "`a` `b` [`c`](https://a.de)")
    }

    @Test func strayPlaceholderCharactersDoNotCrash() {
        #expect(md("A \u{E000}7\u{E001} B") == "A 7 B")
    }

    // Befund 3: Tabellendeklaration verschluckte die Tabelle.
    @Test func tableWithDeclarationLine() {
        let textile = "table(umsatz).\n|_. Jahr |_. Umsatz |\n| 2025 | 10 |\n\nDanach."
        #expect(md(textile) == "| Jahr | Umsatz |\n| ---- | ------ |\n| 2025 | 10     |\n\nDanach.")
    }

    // Befund 4: Emoji in Zellen wurden abgeschnitten.
    @Test func tableCellsKeepUnicodeText() {
        #expect(md("|_. Ort |\n| 📍Berlin |") == "| Ort     |\n| ------- |\n| 📍Berlin |")
    }

    // Befund 5: Leerzeilen in Codeblöcken blieben nicht erhalten.
    @Test func extendedCodeBlockKeepsBlankLines() {
        #expect(md("bc.. A\n\n\nB\n\np. Weiter") == "```\nA\n\n\nB\n```\n\nWeiter")
    }

    @Test func blankLinesBetweenBlocksAreCollapsed() {
        #expect(MarkdownCleanup.collapseBlankLines("a\n\n\n\nb\n\n\n~~~\nc\n\n\n~~~\n\n\n- x\n\n    ```\n    d\n\n\n    ```")
                == "a\n\nb\n\n~~~\nc\n\n\n~~~\n\n- x\n\n    ```\n    d\n\n\n    ```")
    }
}
