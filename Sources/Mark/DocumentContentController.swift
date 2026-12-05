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
        splitView.autosaveName = Self.splitAutosaveName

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

    private static let splitAutosaveName = "MarkEditorPreviewSplit"
    private var didInitialLayout = false

    override func viewDidAppear() {
        super.viewDidAppear()
        guard !didInitialLayout else { return }
        didInitialLayout = true
        // Beim allerersten Start hälftig teilen; danach merkt sich NSSplitView die Position.
        let key = "NSSplitView Subview Frames \(Self.splitAutosaveName)"
        if UserDefaults.standard.object(forKey: key) == nil, mode == .split {
            splitView.setPosition(splitView.bounds.width / 2, ofDividerAt: 0)
        }
    }

    // MARK: Modus

    func setMode(_ newMode: ViewMode, animated: Bool = true) {
        guard newMode != mode else { return }
        let line = mode == .preview ? nil : Optional(editor.syncLine())
        mode = newMode
        ViewMode.lastUsed = newMode
        apply(newMode, animated: animated)
        if newMode == .split, let line {
            DispatchQueue.main.async { self.preview.scroll(toLine: line) }
        }
        onModeChange?(newMode)
    }

    private func apply(_ mode: ViewMode, animated: Bool) {
        let editorCollapsed = mode == .preview
        let previewCollapsed = mode == .editor
        if animated && view.window?.isVisible == true {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                editorItem.animator().isCollapsed = editorCollapsed
                previewItem.animator().isCollapsed = previewCollapsed
            }
        } else {
            editorItem.isCollapsed = editorCollapsed
            previewItem.isCollapsed = previewCollapsed
        }
        if mode != .editor {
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

    func renderNow() {
        renderWork?.cancel()
        renderWork = nil
        let text = editor.text
        renderGeneration += 1
        let generation = renderGeneration
        renderQueue.async { [weak self] in
            let output = MarkdownRenderer.render(text)
            DispatchQueue.main.async {
                guard let self, generation == self.renderGeneration else { return }
                let line = self.mode == .split ? self.editor.syncLine() : nil
                self.preview.show(output, line: line)
            }
        }
    }
}
