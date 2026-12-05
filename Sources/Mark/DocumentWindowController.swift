import AppKit

final class DocumentWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSMenuItemValidation {
    let content = DocumentContentController()
    var editor: EditorViewController { content.editor }

    private var viewModeGroup: NSToolbarItemGroup?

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

        editor.setText(document.text)
        content.documentURL = document.fileURL
        window.contentViewController = content
        // Erst nach dem View Controller setzen, sonst überschreibt dessen Größe den gemerkten Rahmen.
        window.setFrameAutosaveName("MarkDocumentWindow")

        let toolbar = NSToolbar(identifier: "MarkDocumentToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = true
        toolbar.autosavesConfiguration = true
        window.toolbar = toolbar

        content.onModeChange = { [weak self] mode in
            self?.viewModeGroup?.selectedIndex = mode.rawValue
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) wird nicht verwendet") }

    var editorText: String { editor.text }

    func reloadFromDocument() {
        guard let document = document as? MarkdownDocument else { return }
        editor.setText(document.text)
    }

    func documentURLDidChange(_ url: URL?) {
        content.documentURL = url
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if window?.firstResponder === window {
            content.focusPrimaryView()
        }
    }

    // MARK: Aktionen

    @objc func setViewMode(_ sender: Any?) {
        let tag: Int
        if let item = sender as? NSMenuItem { tag = item.tag }
        else if let group = sender as? NSToolbarItemGroup { tag = group.selectedIndex }
        else { return }
        if let mode = ViewMode(rawValue: tag) { content.setMode(mode) }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(setViewMode(_:)) {
            item.state = item.tag == content.mode.rawValue ? .on : .off
        }
        return true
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

    // MARK: Symbolleiste

    static let viewModeItem = NSToolbarItem.Identifier("de.brendler.mark.viewMode")

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Self.viewModeItem]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.viewModeItem, .flexibleSpace, .space]
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier identifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        switch identifier {
        case Self.viewModeItem:
            let modes = ViewMode.allCases
            let group = NSToolbarItemGroup(
                itemIdentifier: identifier,
                images: modes.map { NSImage(systemSymbolName: $0.symbol, accessibilityDescription: $0.title)! },
                selectionMode: .selectOne,
                labels: modes.map(\.title),
                target: self,
                action: #selector(setViewMode(_:))
            )
            group.label = "Ansicht"
            group.paletteLabel = "Ansicht"
            group.toolTip = "Editor, geteilte Ansicht oder Vorschau (⌘1, ⌘2, ⌘3)"
            for (item, mode) in zip(group.subitems, modes) {
                item.toolTip = mode.title
            }
            group.selectedIndex = content.mode.rawValue
            viewModeGroup = group
            return group
        default:
            return nil
        }
    }
}
