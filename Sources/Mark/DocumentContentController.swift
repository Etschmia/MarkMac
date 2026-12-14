import AppKit
import MarkCore

enum ViewMode: Int, CaseIterable {
    case editor = 0, split = 1, preview = 2

    static let defaultsKey = "MarkViewMode"

    static var lastUsed: ViewMode {
        get {
            guard let raw = UserDefaults.standard.object(forKey: defaultsKey) as? Int else { return .split }
            return ViewMode(rawValue: raw) ?? .split
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }

    var title: String {
        switch self {
        case .editor: "Nur Editor"
        case .split: "Editor und Vorschau"
        case .preview: "Nur Vorschau"
        }
    }

    var symbol: String {
        switch self {
        case .editor: "square.and.pencil"
        case .split: "rectangle.split.2x1"
        case .preview: "eye"
        }
    }
}

/// Inhalt eines Dokumentfensters: Editor links, Vorschau rechts, je nach Modus eingeklappt.
/// Kümmert sich um das entprellte Rendern und den synchronen Bildlauf.
final class DocumentContentController: NSSplitViewController {
    let editor = EditorViewController()
    let preview = PreviewViewController()
    private var editorItem: NSSplitViewItem!
    private var previewItem: NSSplitViewItem!

    private(set) var mode: ViewMode = ViewMode.lastUsed
    var onModeChange: ((ViewMode) -> Void)?

    private var renderWork: DispatchWorkItem?
    private let renderQueue = DispatchQueue(label: "de.brendler.mark.render", qos: .userInitiated)
    private var renderGeneration = 0
    private static let debounce: TimeInterval = 0.12

    var documentURL: URL? {
        didSet { preview.documentURL = documentURL }
    }

    /// Übernimmt Text und Art eines Dokuments. Enthält es kein Markdown, bleibt die Vorschau
    /// zunächst ausgeblendet; über „Darstellung“ lässt sie sich jederzeit einblenden.
    func show(_ document: MarkdownDocument) {
        if document.kind != .markdown {
            // Vor dem Einsetzen des Textes, sonst rendert die Vorschau ihn noch unsichtbar.
            editor.kind = document.kind
            if isViewLoaded { setMode(.editor, animated: false) } else { mode = .editor }
        }
        editor.setText(document.text, kind: document.kind)
        documentURL = document.resourceURL
    }

    /// Vor dem Rendern von einfachem Text: Gelegenheit, inzwischen geschriebenes Markdown zu erkennen.
    var onRenderPlainText: (() -> Void)?

    func kindDidChange(_ kind: DocumentKind) {
        guard kind != editor.kind else { return }
        editor.kind = kind
        if mode != .editor { renderNow() }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        splitView.isVertical = true
        splitView.dividerStyle = .thin

        editorItem = NSSplitViewItem(viewController: PaneContainerViewController(content: editor, pane: .editor))
        editorItem.minimumThickness = 260
        editorItem.canCollapse = true
        editorItem.holdingPriority = .defaultLow + 1
        previewItem = NSSplitViewItem(viewController: PaneContainerViewController(content: preview, pane: .preview))
        previewItem.minimumThickness = 260
        previewItem.canCollapse = true
        addSplitViewItem(editorItem)
        addSplitViewItem(previewItem)

        editor.onTextChange = { [weak self] in self?.scheduleRender() }
        editor.onScroll = { [weak self] line in
            guard let self, self.mode == .split else { return }
            self.preview.scroll(toLine: line)
        }
        preview.onScroll = { [weak self] line in
            guard let self, self.mode == .split else { return }
            self.editor.scroll(toLine: line)
        }

        apply(mode, animated: false)
    }

    // MARK: Aufteilung

    /// Die Aufteilung muss beim nächsten Layout (neu) gesetzt werden.
    private var needsDividerPosition = true

    /// Anteil des Editors an der Breite. Selbst gemerkt statt per `autosaveName`: Das speichert
    /// auch eingeklappte Bereiche, und jede Textdatei ohne Vorschau würde die Aufteilung verstellen.
    private static var editorFraction: CGFloat {
        get {
            let defaults = UserDefaults.standard
            if let saved = defaults.object(forKey: "MarkEditorFraction") as? Double { return CGFloat(saved) }
            // Position aus Versionen bis 0.1.0 übernehmen.
            let frames = defaults.stringArray(forKey: "NSSplitView Subview Frames MarkEditorPreviewSplit") ?? []
            let parts = frames.map { $0.components(separatedBy: ", ") }
            guard parts.count == 2, parts.allSatisfy({ $0.count == 6 && $0[4] == "NO" }),
                  let editor = Double(parts[0][2]), let preview = Double(parts[1][2]), editor > 0, preview > 0
            else { return 0.5 }
            return CGFloat(editor / (editor + preview))
        }
        set { UserDefaults.standard.set(Double(newValue), forKey: "MarkEditorFraction") }
    }

    func resetDividerPosition() {
        needsDividerPosition = true
        view.needsLayout = true
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        guard needsDividerPosition, mode == .split, splitView.bounds.width > 0 else { return }
        needsDividerPosition = false
        splitView.setPosition((splitView.bounds.width * Self.editorFraction).rounded(), ofDividerAt: 0)
    }

    override func splitViewDidResizeSubviews(_ notification: Notification) {
        super.splitViewDidResizeSubviews(notification)
        // Nur merken, wenn der Nutzer den Teiler zieht.
        guard notification.userInfo?["NSSplitViewDividerIndex"] != nil, NSApp.currentEvent?.type == .leftMouseDragged,
              mode == .split, !editorItem.isCollapsed, !previewItem.isCollapsed, splitView.bounds.width > 0 else { return }
        Self.editorFraction = splitView.arrangedSubviews[0].frame.width / splitView.bounds.width
    }

    // MARK: Modus

    func setMode(_ newMode: ViewMode, animated: Bool = true) {
        guard newMode != mode else { return }
        let line = mode == .preview ? nil : Optional(editor.syncLine())
        mode = newMode
        // Die Ansicht einer Textdatei soll nicht zur Vorgabe für Markdown-Dokumente werden.
        if editor.kind == .markdown { ViewMode.lastUsed = newMode }
        apply(newMode, animated: animated)
        if newMode == .split, let line {
            DispatchQueue.main.async { self.preview.scroll(toLine: line) }
        }
        onModeChange?(newMode)
    }

    private func apply(_ mode: ViewMode, animated: Bool) {
        let editorCollapsed = mode == .preview
        let previewCollapsed = mode == .editor
        // Beim ersten Einblenden gibt es noch keine Breite, zu der animiert werden könnte.
        if animated && view.window?.isVisible == true && !(mode == .split && needsDividerPosition) {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                editorItem.animator().isCollapsed = editorCollapsed
                previewItem.animator().isCollapsed = previewCollapsed
            }
        } else {
            editorItem.isCollapsed = editorCollapsed
            previewItem.isCollapsed = previewCollapsed
        }
        if mode == .split && needsDividerPosition { view.needsLayout = true }
        if mode == .editor {
            cancelRendering()
        } else {
            preview.activate()
            renderNow()
        }
        focusPrimaryView()
    }

    func focusPrimaryView() {
        guard let window = view.window else { return }
        if mode == .preview, let web = preview.webView {
            window.makeFirstResponder(web)
        } else if isViewLoaded {
            window.makeFirstResponder(editor.textView)
        }
    }

    // MARK: Rendern

    private func scheduleRender() {
        guard mode != .editor else { return }
        renderWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.renderNow() }
        renderWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.debounce, execute: work)
    }

    /// Verwirft geplante Aufträge und das Ergebnis eines laufenden.
    private func cancelRendering() {
        renderWork?.cancel()
        renderWork = nil
        renderGeneration += 1
    }

    func renderNow() {
        cancelRendering()
        if editor.kind == .plain {
            onRenderPlainText?()
            // `kindDidChange` hat dann schon neu gerendert.
            guard editor.kind == .plain else { return }
        }
        let text = editor.text
        let kind = editor.kind
        let generation = renderGeneration
        renderQueue.async { [weak self] in
            let output = MarkdownRenderer.render(text, as: kind)
            DispatchQueue.main.async {
                guard let self, generation == self.renderGeneration else { return }
                let line = self.mode == .split ? self.editor.syncLine() : nil
                self.preview.show(output, line: line)
            }
        }
    }
}
