import AppKit
import MarkCore
import UniformTypeIdentifiers

/// Ein Markdown-Dokument. Der Klassenname ist für die `NSDocumentClass` in der Info.plist
/// fest auf `MarkdownDocument` gesetzt (ohne Modulpräfix).
@objc(MarkdownDocument)
final class MarkdownDocument: NSDocument {
    static let markdownType = "net.daringfireball.markdown"

    /// Inhalt, solange kein Fenster existiert. Mit Fenster ist der Editor maßgeblich.
    var text: String = ""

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
        didSet { notifyResourceURLChange() }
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

    private var baseName: String {
        ((displayName ?? "Dokument") as NSString).deletingPathExtension
    }

    // MARK: - HTML-Export

    /// Hält die unsichtbare Vorschau am Leben, solange Export oder Druck laufen.
    private var activeRenderer: OffscreenRenderer?

    @IBAction func exportHTML(_ sender: Any?) {
        guard let window = windowControllers.first?.window else { return }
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
        let body = try await renderer.render(markdown: markdown, documentURL: resourceURL, exportURL: url)
        let title = HTMLExporter.title(fromMarkdown: markdown, fallback: baseName)
        let html = HTMLExporter.document(title: title, body: body, stylesheet: OffscreenRenderer.stylesheet())
        try html.write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: - Drucken

    /// Druckt die gerenderte Vorschau (immer hell), nicht den Markdown-Quelltext.
    override func printDocument(_ sender: Any?) {
        guard let window = windowControllers.first?.window else { return }
        let markdown = currentText
        Task { @MainActor in
            let renderer = OffscreenRenderer()
            activeRenderer = renderer
            do {
                _ = try await renderer.render(markdown: markdown, documentURL: resourceURL)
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
