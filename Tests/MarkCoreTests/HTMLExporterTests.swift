import Testing
@testable import MarkCore

@Suite struct HTMLExporterTests {
    @Test func buildsStandaloneDocument() {
        let body = MarkdownRenderer.render("# Hallo\n\nText").html
        let doc = HTMLExporter.document(title: "A <B>", body: body, stylesheet: "body{}")
        #expect(doc.hasPrefix("<!DOCTYPE html>"))
        #expect(doc.contains("<title>A &lt;B&gt;</title>"))
        #expect(doc.contains("--mark-background"))
        #expect(doc.contains("body{}"))
        #expect(doc.contains("<h1>Hallo</h1>"))
        #expect(!doc.contains("data-sourcepos"))
        #expect(!doc.contains("<script"))
    }

    @Test func titleFromFirstHeading() {
        #expect(HTMLExporter.title(fromMarkdown: "Intro\n\n# Der *Titel*\n\n# Zweiter", fallback: "x") == "Der Titel")
        #expect(HTMLExporter.title(fromMarkdown: "## Nur H2", fallback: "Datei") == "Datei")
    }
}
