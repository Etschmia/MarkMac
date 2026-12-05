import Foundation
import Testing
@testable import MarkCore

/// Notation: `|` markiert den Cursor, `[` … `]` eine Auswahl im Text.
private func parse(_ marked: String) -> (String, NSRange) {
    var text = marked
    if let open = text.firstIndex(of: "["), let close = text.firstIndex(of: "]"), open < close,
       marked.contains("[") && !marked.contains("|") {
        let loc = text.utf16.distance(from: text.startIndex, to: open)
        text.remove(at: open)
        let closeIndex = text.firstIndex(of: "]")!
        let end = text.utf16.distance(from: text.startIndex, to: closeIndex)
        text.remove(at: closeIndex)
        return (text, NSRange(location: loc, length: end - loc))
    }
    let caret = text.firstIndex(of: "|")!
    let loc = text.utf16.distance(from: text.startIndex, to: caret)
    text.remove(at: caret)
    return (text, NSRange(location: loc, length: 0))
}

private func render(_ text: String, _ sel: NSRange) -> String {
    let ns = text as NSString
    if sel.length == 0 { return ns.replacingCharacters(in: sel, with: "|") }
    let withEnd = ns.replacingCharacters(in: NSRange(location: NSMaxRange(sel), length: 0), with: "]") as NSString
    return withEnd.replacingCharacters(in: NSRange(location: sel.location, length: 0), with: "[")
}

private func run(_ marked: String, _ op: (NSString, NSRange) -> TextEdit) -> String {
    let (text, sel) = parse(marked)
    let edit = op(text as NSString, sel)
    return render(edit.applied(to: text), edit.selection)
}

@Suite struct InlineFormattingTests {
    @Test func boldWrapsSelection() {
        #expect(run("ein [Wort] hier") { MarkdownFormatter.toggleInline(.bold, in: $0, selection: $1) } == "ein **[Wort]** hier")
    }

    @Test func boldUnwrapsWhenMarkersSurround() {
        #expect(run("ein **[Wort]** hier") { MarkdownFormatter.toggleInline(.bold, in: $0, selection: $1) } == "ein [Wort] hier")
    }

    @Test func boldUnwrapsWhenMarkersSelected() {
        #expect(run("ein [**Wort**] hier") { MarkdownFormatter.toggleInline(.bold, in: $0, selection: $1) } == "ein [Wort] hier")
    }

    @Test func caretInWordWrapsWord() {
        #expect(run("ein Wo|rt hier") { MarkdownFormatter.toggleInline(.italic, in: $0, selection: $1) } == "ein *[Wort]* hier")
    }

    @Test func caretOnSpaceInsertsMarkerPair() {
        #expect(run("ein | hier") { MarkdownFormatter.toggleInline(.bold, in: $0, selection: $1) } == "ein **|** hier")
    }

    @Test func selectionWhitespaceStaysOutside() {
        #expect(run("ein[ Wort ]hier") { MarkdownFormatter.toggleInline(.strikethrough, in: $0, selection: $1) } == "ein ~~[Wort]~~ hier")
    }

    @Test func italicDoesNotBreakBold() {
        #expect(run("**[fett]**") { MarkdownFormatter.toggleInline(.italic, in: $0, selection: $1) } == "***[fett]***")
        #expect(run("***[beides]***") { MarkdownFormatter.toggleInline(.italic, in: $0, selection: $1) } == "**[beides]**")
    }

    @Test func inlineCode() {
        #expect(run("nimm [printf] dafür") { MarkdownFormatter.toggleInline(.code, in: $0, selection: $1) } == "nimm `[printf]` dafür")
    }

    @Test func multiLineCodeBecomesBlock() {
        let out = run("[a\nb]") { MarkdownFormatter.toggleInline(.code, in: $0, selection: $1) }
        #expect(out == "```|\na\nb\n```")
    }

    @Test func umlautsAreWordCharacters() {
        #expect(run("schöne Grü|ße") { MarkdownFormatter.toggleInline(.bold, in: $0, selection: $1) } == "schöne **[Grüße]**")
    }
}

@Suite struct HeadingFormattingTests {
    @Test func setsHeadingKeepingCaret() {
        #expect(run("Tit|el") { MarkdownFormatter.setHeading(2, in: $0, selection: $1) } == "## Tit|el")
    }

    @Test func changesLevel() {
        #expect(run("### Tit|el") { MarkdownFormatter.setHeading(1, in: $0, selection: $1) } == "# Tit|el")
    }

    @Test func sameLevelToggles() {
        #expect(run("## Titel|") { MarkdownFormatter.setHeading(2, in: $0, selection: $1) } == "Titel|")
    }

    @Test func emptyLineGetsPrefix() {
        #expect(run("a\n|\nb") { MarkdownFormatter.setHeading(3, in: $0, selection: $1) } == "a\n### |\nb")
    }

    @Test func levelZeroRemoves() {
        #expect(run("#### x|") { MarkdownFormatter.setHeading(0, in: $0, selection: $1) } == "x|")
    }

    @Test func detectsLevel() {
        #expect(MarkdownFormatter.headingLevel("## a") == 2)
        #expect(MarkdownFormatter.headingLevel("#a") == 0)
        #expect(MarkdownFormatter.headingLevel("####### a") == 0)
    }
}

@Suite struct LineStyleFormattingTests {
    @Test func bulletList() {
        #expect(run("[eins\nzwei]") { MarkdownFormatter.toggleLineStyle(.bullet, in: $0, selection: $1) } == "[- eins\n- zwei]")
    }

    @Test func bulletToggleOff() {
        #expect(run("[- eins\n- zwei]") { MarkdownFormatter.toggleLineStyle(.bullet, in: $0, selection: $1) } == "[eins\nzwei]")
    }

    @Test func numberedRenumbersAndConverts() {
        #expect(run("[- eins\n\n- zwei]") { MarkdownFormatter.toggleLineStyle(.numbered, in: $0, selection: $1) } == "[1. eins\n\n2. zwei]")
    }

    @Test func taskList() {
        #expect(run("kau|fen") { MarkdownFormatter.toggleLineStyle(.task, in: $0, selection: $1) } == "- [ ] kau|fen")
        #expect(run("- [x] kau|fen") { MarkdownFormatter.toggleLineStyle(.task, in: $0, selection: $1) } == "kau|fen")
    }

    @Test func keepsIndentation() {
        #expect(run("  [- a]") { MarkdownFormatter.toggleLineStyle(.numbered, in: $0, selection: $1) } == "[  1. a]")
    }

    @Test func quoteAddsAndRemoves() {
        #expect(run("[a\n\nb]") { MarkdownFormatter.toggleLineStyle(.quote, in: $0, selection: $1) } == "[> a\n>\n> b]")
        #expect(run("[> a\n>\n> b]") { MarkdownFormatter.toggleLineStyle(.quote, in: $0, selection: $1) } == "[a\n\nb]")
    }

    @Test func selectionEndingAtLineStartExcludesNextLine() {
        #expect(run("[a\n]b") { MarkdownFormatter.toggleLineStyle(.bullet, in: $0, selection: $1) } == "[- a]\nb")
    }
}

@Suite struct BlockFormattingTests {
    @Test func codeBlockOnEmptyLine() {
        #expect(run("|") { MarkdownFormatter.codeBlock(in: $0, selection: $1) } == "```\n|\n```")
    }

    @Test func codeBlockToggleOff() {
        #expect(run("[```\nx\n```]") { MarkdownFormatter.codeBlock(in: $0, selection: $1) } == "[x]")
    }

    @Test func linkFromSelection() {
        #expect(run("siehe [hier] bitte") { MarkdownFormatter.link(in: $0, selection: $1, url: nil) } == "siehe [hier]([https://]) bitte")
    }

    @Test func linkWithClipboardURL() {
        #expect(run("siehe [hier] bitte") { MarkdownFormatter.link(in: $0, selection: $1, url: "https://a.de") } == "siehe [hier](https://a.de)| bitte")
    }

    @Test func linkFromSelectedURL() {
        #expect(run("[https://a.de]") { MarkdownFormatter.link(in: $0, selection: $1, url: nil) } == "[|](https://a.de)")
    }

    @Test func imageAtCaret() {
        #expect(run("x |") { MarkdownFormatter.link(in: $0, selection: $1, url: nil, image: true) } == "x ![|](https://)")
    }

    @Test func horizontalRuleAfterParagraph() {
        #expect(run("Absatz|\nweiter") { MarkdownFormatter.horizontalRule(in: $0, selection: $1) } == "Absatz\n\n---\n|\nweiter")
    }

    @Test func horizontalRuleOnEmptyLine() {
        #expect(run("a\n\n|") { MarkdownFormatter.horizontalRule(in: $0, selection: $1) } == "a\n\n---\n|")
    }

    @Test func tableSelectsFirstHeader() {
        let out = run("Text|") { MarkdownFormatter.table(in: $0, selection: $1) }
        #expect(out.hasPrefix("Text\n\n| [Spalte 1] | Spalte 2 |"))
        #expect(MarkdownRenderer.render(out.replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "]", with: "")).html.contains("<table"))
    }
}
