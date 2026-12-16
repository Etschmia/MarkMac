import AppKit
import MarkCore
import UniformTypeIdentifiers

/// Ein Markdown- oder Textdokument. Der Klassenname ist für die `NSDocumentClass` in der
/// Info.plist fest auf `MarkdownDocument` gesetzt (ohne Modulpräfix).
@objc(MarkdownDocument)
final class MarkdownDocument: NSDocument {
    static let markdownType = "net.daringfireball.markdown"
    /// Typ aller übrigen Textdateien, gleich welcher Endung (siehe `MarkDocumentController`).
    static let plainTextType = "public.plain-text"

    /// Inhalt, solange kein Fenster existiert. Mit Fenster ist der Editor maßgeblich.
    var text: String = ""

    /// Markdown, einfacher Text oder Quelltext – nach Dateiname und Inhalt.
    private(set) var kind: DocumentKind = .markdown

    /// Kodierung der gelesenen Textdatei; Sichern behält sie bei.
    private var fileEncoding = DecodedText(text: "")

    /// Name der zuletzt gelesenen Datei: bei Duplikaten und wiederhergestellten Entwürfen
    /// der einzige Hinweis auf die Endung.
    private var contentsFileName: String?

    private func updateKind(text: String) {
        let name = fileURL?.lastPathComponent ?? (fileType == Self.plainTextType ? contentsFileName : nil)
        let new = name.map { DocumentKind.detect(fileName: $0, text: text) } ?? .markdown
        guard new != kind else { return }
        kind = new
        for controller in editorWindowControllers { controller.documentKindDidChange(new) }
    }

    /// Wer in eine einfache Textdatei Markdown schreibt, bekommt es auch gerendert.
    func recognizeMarkdown() {
        guard kind == .plain, DocumentKind.looksLikeMarkdown(currentText) else { return }
        kind = .markdown
        for controller in editorWindowControllers { controller.documentKindDidChange(kind) }
    }

    /// Vorgeschlagener Name für importierte, noch ungespeicherte Dokumente.
    var draftName: String?

    /// Herkunft eines importierten Entwurfs (HTML/Textile). Bis zum ersten Sichern lösen
    /// Vorschau, Export und Druck relative Bilder und Links von dort aus auf.
    var sourceURL: URL? {
        didSet { notifyResourceURLChange() }
    }

    /// Bezugsort für relative Pfade: die Datei selbst, sonst die Importquelle.
    var resourceURL: URL? { fileURL ?? sourceURL }

    /// Ein leeres, unberührtes „Ohne Titel“-Dokument (z. B. nach ⌘T). Wie bei TextEdit
    /// ersetzt eine danach geöffnete Datei es im selben Fenster bzw. Tab.
    var isTransient: Bool {
        fileURL == nil && sourceURL == nil && draftName == nil && !isDocumentEdited
            && !hasUnautosavedChanges && currentText.isEmpty
    }

    override class var autosavesInPlace: Bool { true }

    override var fileURL: URL? {
        didSet {
            notifyResourceURLChange()
            // Umbenannt oder unter neuem Namen gesichert: `notiz.txt` → `notiz.sql`.
            if let name = fileURL?.lastPathComponent, name != oldValue?.lastPathComponent { updateKind(text: currentText) }
        }
    }

    private func notifyResourceURLChange() {
        for controller in editorWindowControllers {
            controller.documentURLDidChange(resourceURL)
        }
    }

    // Die Importquelle auch über einen Neustart hinweg behalten (wiederhergestellte Entwürfe).
    private static let sourceURLKey = "MarkSourceURL"

    override func encodeRestorableState(with coder: NSCoder) {
        super.encodeRestorableState(with: coder)
        if fileURL == nil, let sourceURL { coder.encode(sourceURL as NSURL, forKey: Self.sourceURLKey) }
    }

    override func restoreState(with coder: NSCoder) {
        super.restoreState(with: coder)
        if sourceURL == nil, let url = coder.decodeObject(of: NSURL.self, forKey: Self.sourceURLKey) {
            sourceURL = url as URL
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
        if typeName == Self.plainTextType {
            if let data = TextDecoding.encode(text, like: fileEncoding) { return data }
            // Ein neues Zeichen passt nicht in die alte Kodierung.
            fileEncoding = DecodedText(text: "")
        }
        return Data(text.utf8)
    }

    override func read(from url: URL, ofType typeName: String) throws {
        contentsFileName = url.lastPathComponent
        try super.read(from: url, ofType: typeName)
    }

    override func read(from data: Data, ofType typeName: String) throws {
        if let format = fileURL.flatMap({ ImportFormat(fileExtension: $0.pathExtension) }) {
            text = Importer.markdown(from: data, format: format)
        } else if typeName == Self.plainTextType {
            guard let decoded = TextDecoding.decodePreservingEncoding(data) else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [
                    NSLocalizedDescriptionKey: "„\(fileURL?.lastPathComponent ?? "Die Datei")“ ist keine Textdatei.",
                    NSLocalizedRecoverySuggestionErrorKey: "Mark öffnet Markdown, HTML, Textile und alle Arten von reinem Text.",
                ])
            }
            text = decoded.text
            fileEncoding = decoded
            fileEncoding.text = ""
        } else {
            text = TextDecoding.decode(data)
        }
        updateKind(text: text)
        // Bei „Zurücksetzen auf" oder externer Änderung den Editor neu befüllen.
        for controller in editorWindowControllers {
            controller.reloadFromDocument()
        }
    }

    override func defaultDraftName() -> String {
        draftName ?? super.defaultDraftName()
    }

    // MARK: - Bearbeitet-Punkt

    override func updateChangeCount(_ change: NSDocument.ChangeType) {
        super.updateChangeCount(change)
        TabCoordinator.shared.editedStateDidChange()
    }

    /// Nach dem (auch automatischen) Sichern; dazu gehört nicht unbedingt ein Ereignis im Fenster.
    override func updateChangeCount(withToken changeCountToken: Any, for saveOperation: NSDocument.SaveOperationType) {
        super.updateChangeCount(withToken: changeCountToken, for: saveOperation)
        TabCoordinator.shared.editedStateDidChange()
    }

    // MARK: - Dateitypen beim Sichern

    override class func isNativeType(_ type: String) -> Bool {
        type == markdownType || type == plainTextType
    }

    override func writableTypes(for saveOperation: NSDocument.SaveOperationType) -> [String] {
        fileType == Self.plainTextType ? [Self.plainTextType, Self.markdownType] : [Self.markdownType, Self.plainTextType]
    }

    /// Textdateien behalten ihre Endung (`.sh`, `.sql` …), auch beim Duplizieren und in der Sicherung.
    override func fileNameExtension(
        forType typeName: String, saveOperation: NSDocument.SaveOperationType
    ) -> String? {
        guard typeName == Self.plainTextType else {
            return super.fileNameExtension(forType: typeName, saveOperation: saveOperation)
        }
        guard fileType == Self.plainTextType, let name = fileURL?.lastPathComponent ?? contentsFileName else { return "txt" }
        let ext = (name as NSString).pathExtension
        return ext.isEmpty ? nil : ext
    }

    /// Im Sichern-Dialog darf man jede Endung eintippen, z. B. `abfrage.sql`.
    override func prepareSavePanel(_ savePanel: NSSavePanel) -> Bool {
        savePanel.allowsOtherFileTypes = true
        savePanel.isExtensionHidden = false
        return super.prepareSavePanel(savePanel)
    }

    private var baseName: String {
        ((displayName ?? "Dokument") as NSString).deletingPathExtension
    }

    // MARK: - HTML-Export

    /// Hält die unsichtbare Vorschau am Leben, solange Export oder Druck laufen.
    private var activeRenderer: OffscreenRenderer?

    @IBAction func exportHTML(_ sender: Any?) {
        guard let window = windowControllers.first?.window else { return }
        recognizeMarkdown()
        let panel = NSSavePanel()
        panel.title = "Als HTML exportieren"
        panel.prompt = "Exportieren"
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = baseName + ".html"
        panel.directoryURL = resourceURL?.deletingLastPathComponent()
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        let markdown = currentText
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            Task { @MainActor in
                do {
                    try await self.exportHTML(markdown: markdown, to: url)
                } catch {
                    self.presentError(error, modalFor: window, delegate: nil, didPresent: nil, contextInfo: nil)
                }
            }
        }
    }

    @MainActor
    func exportHTML(markdown: String, to url: URL) async throws {
        let renderer = OffscreenRenderer()
        activeRenderer = renderer
        defer { activeRenderer = nil }
        let body = try await renderer.render(markdown: markdown, kind: kind, documentURL: resourceURL, exportURL: url)
        let title = kind == .markdown ? HTMLExporter.title(fromMarkdown: markdown, fallback: baseName) : baseName
        let html = HTMLExporter.document(title: title, body: body, stylesheet: OffscreenRenderer.stylesheet())
        try html.write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: - Drucken

    /// Druckt die gerenderte Vorschau (immer hell), nicht den Markdown-Quelltext.
    override func printDocument(_ sender: Any?) {
        guard let window = windowControllers.first?.window else { return }
        recognizeMarkdown()
        let markdown = currentText
        Task { @MainActor in
            let renderer = OffscreenRenderer()
            activeRenderer = renderer
            do {
                _ = try await renderer.render(markdown: markdown, kind: kind, documentURL: resourceURL)
            } catch {
                activeRenderer = nil
                presentError(error, modalFor: window, delegate: nil, didPresent: nil, contextInfo: nil)
                return
            }
            let info = (printInfo.copy() as? NSPrintInfo) ?? NSPrintInfo.shared
            info.horizontalPagination = .fit
            info.verticalPagination = .automatic
            info.isVerticallyCentered = false
            let operation = renderer.webView.printOperation(with: info)
            operation.jobTitle = baseName
            operation.showsPrintPanel = true
            operation.showsProgressPanel = true
            // WKWebView braucht für den Druck eine Rahmengröße.
            operation.view?.frame = NSRect(origin: .zero, size: info.paperSize)
            operation.runModal(
                for: window, delegate: self,
                didRun: #selector(printOperationDidRun(_:success:contextInfo:)), contextInfo: nil
            )
        }
    }

    @objc private func printOperationDidRun(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
        activeRenderer = nil
    }
}
