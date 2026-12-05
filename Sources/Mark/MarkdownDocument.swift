import AppKit
import MarkCore

/// Ein Markdown-Dokument. Der Klassenname ist für die `NSDocumentClass` in der Info.plist
/// fest auf `MarkdownDocument` gesetzt (ohne Modulpräfix).
@objc(MarkdownDocument)
final class MarkdownDocument: NSDocument {
    static let markdownType = "net.daringfireball.markdown"

    /// Inhalt, solange kein Fenster existiert. Mit Fenster ist der Editor maßgeblich.
    var text: String = ""

    /// Vorgeschlagener Name für importierte, noch ungespeicherte Dokumente.
    var draftName: String?

    override class var autosavesInPlace: Bool { true }

    override var fileURL: URL? {
        didSet {
            for controller in editorWindowControllers {
                controller.documentURLDidChange(fileURL)
            }
        }
    }

    override func makeWindowControllers() {
        addWindowController(DocumentWindowController(document: self))
    }

    private var editorWindowControllers: [DocumentWindowController] {
        windowControllers.compactMap { $0 as? DocumentWindowController }
    }

    /// Aktueller Text, aus dem Editor gelesen, falls ein Fenster offen ist.
    var currentText: String {
        editorWindowControllers.first?.editorText ?? text
    }

    override func data(ofType typeName: String) throws -> Data {
        text = currentText
        return Data(text.utf8)
    }

    override func read(from data: Data, ofType typeName: String) throws {
        if let format = fileURL.flatMap({ ImportFormat(fileExtension: $0.pathExtension) }) {
            text = Importer.markdown(from: data, format: format)
        } else {
            text = TextDecoding.decode(data)
        }
        // Bei „Zurücksetzen auf" oder externer Änderung den Editor neu befüllen.
        for controller in editorWindowControllers {
            controller.reloadFromDocument()
        }
    }

    override func defaultDraftName() -> String {
        draftName ?? super.defaultDraftName()
    }
}
