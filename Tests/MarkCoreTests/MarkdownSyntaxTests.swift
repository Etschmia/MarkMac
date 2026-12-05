import Foundation
import Testing
@testable import MarkCore

@Suite struct MarkdownSyntaxTests {
    private func tokens(_ text: String) -> [(MarkdownSyntax.Kind, String)] {
        let ns = text as NSString
        return MarkdownSyntax.tokens(in: ns, range: NSRange(location: 0, length: ns.length))
            .map { ($0.kind, ns.substring(with: $0.range)) }
    }

    private func has(_ list: [(MarkdownSyntax.Kind, String)], _ kind: MarkdownSyntax.Kind, _ text: String) -> Bool {
        list.contains { $0.0 == kind && $0.1 == text }
    }

    @Test func headings() {
        let t = tokens("## Titel *mit* Stil\n")
        #expect(has(t, .heading(2), "## Titel *mit* Stil"))
        #expect(has(t, .marker, "##"))
        #expect(has(t, .emphasis, "*mit*"))
        #expect(tokens("#Kein Titel").allSatisfy { $0.0 != .heading(1) })
    }

    @Test func emphasisStrongStrike() {
        let t = tokens("a **fett** b *kursiv* c _auch_ d ~~weg~~")
        #expect(has(t, .strong, "**fett**"))
        #expect(has(t, .emphasis, "*kursiv*"))
        #expect(has(t, .emphasis, "_auch_"))
        #expect(has(t, .strikethrough, "~~weg~~"))
        #expect(has(t, .marker, "**"))
    }

    @Test func snakeCaseIsNotEmphasis() {
        #expect(!tokens("eine_variable_hier").contains { $0.0 == .emphasis })
    }

    @Test func codeSpanHidesInnerMarkup() {
        let t = tokens("vor `*nicht kursiv*` nach")
        #expect(has(t, .codeSpan, "`*nicht kursiv*`"))
        #expect(!t.contains { $0.0 == .emphasis })
    }

    @Test func escapedStarIsNotEmphasis() {
        #expect(!tokens(#"\*kein\* Stil"#).contains { $0.0 == .emphasis })
    }

    @Test func links() {
        let t = tokens("Ein [Link](https://x.org) und ![Bild](a.png) und https://y.org.")
        #expect(has(t, .linkText, "Link"))
        #expect(has(t, .linkURL, "https://x.org"))
        #expect(has(t, .linkText, "Bild"))
        #expect(has(t, .linkURL, "a.png"))
        #expect(has(t, .linkURL, "https://y.org"))
    }

    @Test func listsAndTasks() {
        let t = tokens("- [x] erledigt\n1. eins\n  * tief")
        #expect(has(t, .listMarker, "-"))
        #expect(has(t, .taskBox, "[x]"))
        #expect(has(t, .listMarker, "1."))
        #expect(has(t, .listMarker, "*"))
    }

    @Test func quoteAndRule() {
        let t = tokens("> zitiert\n\n---\n")
        #expect(has(t, .blockquote, "> zitiert"))
        #expect(has(t, .marker, "> "))
        #expect(has(t, .horizontalRule, "---"))
    }

    @Test func fencedCodeBlocks() {
        let text = "```swift\nlet *x* = 1\n```\nnach *aussen*\n"
        let t = tokens(text)
        #expect(has(t, .codeFence, "```swift"))
        #expect(has(t, .codeBlock, "let *x* = 1"))
        #expect(has(t, .codeFence, "```"))
        #expect(has(t, .emphasis, "*aussen*"))
        #expect(!has(t, .emphasis, "*x*"))
    }

    @Test func partialRangeKnowsFenceState() {
        let text = "```\ncode *a*\n```\n" as NSString
        let inner = text.range(of: "code")
        let t = MarkdownSyntax.tokens(in: text, range: inner)
        #expect(t.count == 1)
        #expect(t.first?.kind == .codeBlock)
    }

    @Test func tables() {
        let t = tokens("| A | B |\n|---|:-:|\n| 1 | 2 |")
        #expect(has(t, .tableDelimiter, "|---|:-:|"))
        #expect(t.filter { $0.0 == .marker && $0.1 == "|" }.count == 6)
    }

    @Test func footnotesAndHTML() {
        let t = tokens("Text[^1] mit <kbd>X</kbd>\n\n[^1]: Notiz")
        #expect(has(t, .footnote, "[^1]"))
        #expect(has(t, .footnote, "[^1]:"))
        #expect(has(t, .html, "<kbd>"))
    }

    @Test func fenceLineCount() {
        #expect(MarkdownSyntax.fenceLineCount(in: "a\n```\nb\n```\n~~~py\n") == 3)
    }
}
