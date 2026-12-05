import Foundation
import Testing
@testable import MarkCore

@Suite struct TextDecodingTests {
    @Test func plainUTF8() {
        #expect(TextDecoding.decode(Data("Grüße # Titel".utf8)) == "Grüße # Titel")
    }

    @Test func utf8WithBOMDropsMark() {
        let data = Data([0xEF, 0xBB, 0xBF]) + Data("abc".utf8)
        #expect(TextDecoding.decode(data) == "abc")
    }

    @Test func utf16WithBOM() {
        let data = "Ärger".data(using: .utf16)!
        #expect(TextDecoding.decode(data) == "Ärger")
    }

    @Test func latin1FallsBackToWindows1252() {
        let data = "Größe €".data(using: .windowsCP1252)!
        #expect(TextDecoding.decode(data) == "Größe €")
    }

    @Test func htmlDeclaredCharsetIsHonoured() {
        let html = "<html><head><meta charset=\"iso-8859-1\"></head><body>Bär</body></html>"
        let data = html.data(using: .isoLatin1)!
        #expect(TextDecoding.decode(data).contains("Bär"))
        #expect(TextDecoding.declaredHTMLCharset(in: data) == .isoLatin1)
    }
}

@Suite struct ImportFormatTests {
    @Test func detectsFormats() {
        #expect(ImportFormat(fileExtension: "HTML") == .html)
        #expect(ImportFormat(fileExtension: "htm") == .html)
        #expect(ImportFormat(fileExtension: "textile") == .textile)
        #expect(ImportFormat(fileExtension: "md") == nil)
        #expect(ImportFormat(fileExtension: "markdown") == nil)
    }

    @Test func draftNameDropsExtension() {
        #expect(ImportFormat.draftName(for: URL(fileURLWithPath: "/tmp/Notiz.v2.html")) == "Notiz.v2")
    }
}
