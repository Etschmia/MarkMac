import AppKit

final class DocumentWindowController: NSWindowController, NSWindowDelegate {
    let editor = EditorViewController()

    init(document: MarkdownDocument) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: true
        )
        window.tabbingIdentifier = "de.brendler.mark.document"
        window.tabbingMode = .automatic
        window.contentMinSize = NSSize(width: 420, height: 300)
        window.toolbarStyle = .unified
        super.init(window: window)
        shouldCascadeWindows = true
        window.delegate = self
        window.contentViewController = editor
        // Erst nach dem View Controller setzen, sonst überschreibt dessen Größe den gemerkten Rahmen.
        window.setFrameAutosaveName("MarkDocumentWindow")
        editor.setText(document.text)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) wird nicht verwendet") }

    var editorText: String { editor.text }

    func reloadFromDocument() {
        guard let document = document as? MarkdownDocument else { return }
        editor.setText(document.text)
    }

    override func windowDidLoad() {
        super.windowDidLoad()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        window?.makeFirstResponder(editor.textView)
    }

    /// „+"-Knopf in der Tab-Leiste bzw. „Neuer Tab": leeres Dokument als Tab dieses Fensters.
    @IBAction override func newWindowForTab(_ sender: Any?) {
        guard let window,
              let document = try? NSDocumentController.shared.openUntitledDocumentAndDisplay(false)
        else { return }
        document.makeWindowControllers()
        if let newWindow = document.windowControllers.first?.window {
            window.addTabbedWindow(newWindow, ordered: .above)
            newWindow.makeKeyAndOrderFront(nil)
        }
    }
}
