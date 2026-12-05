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

    @Test func forbidsScriptsInExportedFile() {
        let doc = HTMLExporter.document(title: "x", body: "<p onclick=\"alert(1)\">a</p>", stylesheet: "")
        #expect(doc.contains("http-equiv=\"Content-Security-Policy\""))
        #expect(HTMLExporter.contentSecurityPolicy.contains("script-src 'none'"))
        #expect(HTMLExporter.contentSecurityPolicy.contains("form-action 'none'"))
        // Die Richtlinie steht vor dem ersten Inhalt, den der Browser auswertet.
        let csp = doc.range(of: "Content-Security-Policy")!.lowerBound
        #expect(csp < doc.range(of: "<style>")!.lowerBound)
    }

    @Test func titleFromFirstHeading() {
        #expect(HTMLExporter.title(fromMarkdown: "Intro\n\n# Der *Titel*\n\n# Zweiter", fallback: "x") == "Der Titel")
        #expect(HTMLExporter.title(fromMarkdown: "## Nur H2", fallback: "Datei") == "Datei")
    }
}
