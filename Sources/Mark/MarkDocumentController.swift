import AppKit
import MarkCore
import UniformTypeIdentifiers

/// Fängt das Öffnen von HTML- und Textile-Dateien ab: Sie werden nach Markdown konvertiert
/// und als neues, ungespeichertes Dokument geöffnet. Die Originaldatei bleibt unberührt.
final class MarkDocumentController: NSDocumentController {
    /// Alles außer Markdown und den Importformaten gilt als Text, auch mit unbekannter Endung.
    /// Das System hält z. B. `.ts` für Video; ob es wirklich Text ist, prüft das Dokument beim Lesen.
    override func typeForContents(of url: URL) throws -> String {
        if DocumentKind.isMarkdownFile(url.lastPathComponent) { return MarkdownDocument.markdownType }
        if ImportFormat(fileExtension: url.pathExtension) != nil { return try super.typeForContents(of: url) }
        if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            return try super.typeForContents(of: url)
        }
        return MarkdownDocument.plainTextType
    }

    /// Der Öffnen-Dialog zeigt alle Dateien wählbar, nicht nur bekannte Endungen.
    override func beginOpenPanel(
        _ openPanel: NSOpenPanel, forTypes inTypes: [String]?, completionHandler: @escaping (Int) -> Void
    ) {
        super.beginOpenPanel(openPanel, forTypes: nil, completionHandler: completionHandler)
    }

    override func openDocument(
        withContentsOf url: URL,
        display displayDocument: Bool,
        completionHandler: @escaping (NSDocument?, Bool, (any Error)?) -> Void
    ) {
        // Leeren Tab bzw. leeres Fenster wiederverwenden, statt ein neues Fenster zu öffnen.
        let transient = displayDocument ? transientDocument() : nil

        guard let format = ImportFormat(fileExtension: url.pathExtension) else {
            guard let transient else {
                super.openDocument(withContentsOf: url, display: displayDocument, completionHandler: completionHandler)
                return
            }
            super.openDocument(withContentsOf: url, display: false) { [weak self] document, alreadyOpen, error in
                if let document = document as? MarkdownDocument, !alreadyOpen {
                    self?.show(document, replacing: transient)
                } else {
                    document?.showWindows()
                }
                completionHandler(document, alreadyOpen, error)
            }
            return
        }
        do {
            let document = try importDocument(from: url, format: format, display: displayDocument && transient == nil)
            if let transient { show(document, replacing: transient) }
            completionHandler(document, false, nil)
        } catch {
            completionHandler(nil, false, error)
        }
    }

    /// Das vorderste Dokument, wenn es leer und unberührt ist.
    private func transientDocument() -> MarkdownDocument? {
        let front = NSApp.orderedWindows
            .lazy
            .compactMap { $0.windowController as? DocumentWindowController }
            .first?.document as? MarkdownDocument
        guard let front, front.isTransient, front.windowControllers.count == 1 else { return nil }
        return front
    }

    /// Zeigt ein neu geöffnetes Dokument im Fenster des leeren Dokuments, sonst normal.
    private func show(_ document: MarkdownDocument, replacing transient: MarkdownDocument) {
        guard transient.isTransient,
              let controller = transient.windowControllers.first as? DocumentWindowController,
              document.windowControllers.isEmpty
        else {
            if document.windowControllers.isEmpty { document.makeWindowControllers() }
            document.showWindows()
            return
        }
        controller.adopt(document, replacing: transient)
        document.showWindows()
    }

    @discardableResult
    func importDocument(from url: URL, format: ImportFormat, display: Bool) throws -> MarkdownDocument {
        let data = try Data(contentsOf: url)
        let markdown = Importer.markdown(from: data, format: format)
        let document = try makeDraft(
            text: markdown, name: ImportFormat.draftName(for: url), source: url, markEdited: true, display: display
        )
        noteNewRecentDocumentURL(url)
        return document
    }

    /// Neues, ungesichertes Dokument mit vorgegebenem Text und Namen.
    /// `markEdited`: als geändert markieren, damit Autosave einen Entwurf anlegt
    /// und beim Schließen nachgefragt wird.
    private func makeDraft(
        text: String, name: String, source: URL? = nil, markEdited: Bool, display: Bool
    ) throws -> MarkdownDocument {
        guard let document = try makeUntitledDocument(ofType: MarkdownDocument.markdownType) as? MarkdownDocument else {
            throw CocoaError(.fileReadUnknown)
        }
        document.text = text
        document.draftName = name
        document.sourceURL = source
        addDocument(document)
        if markEdited { document.updateChangeCount(.changeDone) }
        if display {
            document.makeWindowControllers()
            document.showWindows()
        }
        return document
    }

    func openDraft(text: String, name: String, markEdited: Bool) {
        do {
            _ = try makeDraft(text: text, name: name, markEdited: markEdited, display: true)
        } catch {
            presentError(error)
        }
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
