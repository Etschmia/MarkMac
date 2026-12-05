import AppKit
import MarkCore
import UniformTypeIdentifiers

/// Fängt das Öffnen von HTML- und Textile-Dateien ab: Sie werden nach Markdown konvertiert
/// und als neues, ungespeichertes Dokument geöffnet. Die Originaldatei bleibt unberührt.
final class MarkDocumentController: NSDocumentController {
    override func openDocument(
        withContentsOf url: URL,
        display displayDocument: Bool,
        completionHandler: @escaping (NSDocument?, Bool, (any Error)?) -> Void
    ) {
        guard let format = ImportFormat(fileExtension: url.pathExtension) else {
            super.openDocument(withContentsOf: url, display: displayDocument, completionHandler: completionHandler)
            return
        }
        do {
            let document = try importDocument(from: url, format: format, display: displayDocument)
            completionHandler(document, false, nil)
        } catch {
            completionHandler(nil, false, error)
        }
    }

    @discardableResult
    func importDocument(from url: URL, format: ImportFormat, display: Bool) throws -> MarkdownDocument {
        let data = try Data(contentsOf: url)
        let markdown = Importer.markdown(from: data, format: format)
        guard let document = try makeUntitledDocument(ofType: MarkdownDocument.markdownType) as? MarkdownDocument else {
            throw CocoaError(.fileReadUnknown)
        }
        document.text = markdown
        document.draftName = ImportFormat.draftName(for: url)
        addDocument(document)
        // Ungespeicherte Änderung markieren, damit Autosave einen Entwurf anlegt
        // und beim Schließen nachgefragt wird.
        document.updateChangeCount(.changeDone)
        if display {
            document.makeWindowControllers()
            document.showWindows()
        }
        noteNewRecentDocumentURL(url)
        return document
    }

    /// „Ablage › Importieren…": HTML oder Textile wählen und konvertiert öffnen.
    @objc func importDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.title = "Importieren"
        panel.prompt = "Importieren"
        panel.message = "HTML- oder Textile-Datei wählen. Sie wird als neues Markdown-Dokument geöffnet."
        panel.allowsMultipleSelection = true
        var types: [UTType] = [.html]
        if let textile = UTType(filenameExtension: "textile") { types.append(textile) }
        panel.allowedContentTypes = types
        panel.begin { [weak self] response in
            guard response == .OK, let self else { return }
            for url in panel.urls {
                guard let format = ImportFormat(fileExtension: url.pathExtension) else { continue }
                do {
                    try self.importDocument(from: url, format: format, display: true)
                } catch {
                    self.presentError(error)
                }
            }
        }
    }
}
