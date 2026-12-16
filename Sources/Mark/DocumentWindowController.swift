import AppKit
import MarkCore

final class DocumentWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSMenuItemValidation {
    let content = DocumentContentController()
    private(set) lazy var root = WindowRootController(content: content)
    var editor: EditorViewController { content.editor }

    private var viewModeGroup: NSToolbarItemGroup?

    init(document: MarkdownDocument) {
        let window = MarkWindow(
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

        content.show(document)
        window.contentViewController = root
        // Erst nach dem View Controller setzen, sonst überschreibt dessen Größe den gemerkten Rahmen.
        // Der Split-View-Controller würde das Fenster sonst auf seine Mindestgröße schrumpfen.
        window.setContentSize(NSSize(width: 1100, height: 760))
        // Nur ein Fenster kann den Namen belegen; weitere übernehmen den gemerkten Rahmen
        // (AppKit versetzt sie dann treppenartig).
        if !window.setFrameAutosaveName(Self.frameName) {
            window.setFrame(from: Self.frameName)
            // Treppenartig unter das vorderste Dokumentfenster setzen.
            if let other = NSApp.orderedWindows.first(where: { $0.windowController is DocumentWindowController }) {
                let topLeft = NSPoint(x: other.frame.minX + 26, y: other.frame.maxY - 26)
                window.setFrameTopLeftPoint(topLeft)
                if let screen = other.screen {
                    window.setFrame(window.constrainFrameRect(window.frame, to: screen), display: false)
                }
            }
        }

        let toolbar = NSToolbar(identifier: "MarkDocumentToolbar.v2")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = true
        toolbar.autosavesConfiguration = true
        window.toolbar = toolbar

        content.onModeChange = { [weak self] mode in
            self?.viewModeGroup?.selectedIndex = mode.rawValue
        }
        content.onRenderPlainText = { [weak self] in
            (self?.document as? MarkdownDocument)?.recognizeMarkdown()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) wird nicht verwendet") }

    static let frameName = "MarkDocumentWindow"

    var editorText: String { editor.text }

    func reloadFromDocument() {
        guard let document = document as? MarkdownDocument else { return }
        editor.setText(document.text, kind: document.kind)
    }

    /// Übernimmt ein anderes Dokument in dieses Fenster (Ersatz eines leeren Tabs).
    func adopt(_ newDocument: MarkdownDocument, replacing old: MarkdownDocument) {
        old.removeWindowController(self)
        newDocument.addWindowController(self)
        content.show(newDocument)
        synchronizeWindowTitleWithDocumentName()
        updateEditedMark()
        old.close()
    }

    func documentURLDidChange(_ url: URL?) {
        content.documentURL = url
    }

    func documentKindDidChange(_ kind: DocumentKind) {
        content.kindDidChange(kind)
    }

    /// Kommt nach jedem Ereignis: Titel, Bearbeitet-Punkt und Reihenfolge der Tabs nachführen.
    func windowDidUpdate(_ notification: Notification) {
        updateEditedMark()
    }

    /// Punkt am Tab, solange das Dokument ungesicherte Änderungen hat: in der Seitenleiste und in der
    /// Tab-Leiste oben. „Bearbeitet“ im Fenstertitel pflegt AppKit selbst. Wird sehr oft aufgerufen.
    func updateEditedMark() {
        root.sidebar.reloadIfNeeded()
        guard let tab = window?.tab else { return }
        let isEdited = (document as? NSDocument)?.isDocumentEdited ?? false
        guard isEdited != (tab.accessoryView != nil) else { return }
        tab.accessoryView = isEdited ? EditedDot() : nil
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

    /// Formatierung, wenn der Editor nicht im Fokus ist (z. B. „Nur Vorschau"):
    /// Editor einblenden, fokussieren und den Befehl dort ausführen.
    @objc func applyFormat(_ sender: Any?) {
        if content.mode == .preview { content.setMode(.split) }
        window?.makeFirstResponder(editor.textView)
        editor.textView.applyFormat(sender)
    }

    // MARK: Zoom

    private enum Pane { case editor, preview }

    /// Der Bereich, auf den ⌘+ / ⌘− / ⌘0 wirken: der sichtbare bzw. fokussierte.
    private var zoomPane: Pane {
        switch content.mode {
        case .editor: return .editor
        case .preview: return .preview
        case .split:
            if let responder = window?.firstResponder as? NSView, let web = content.preview.webView,
               responder.isDescendant(of: web) {
                return .preview
            }
            return .editor
        }
    }

    private var paneZoom: Double {
        get { zoomPane == .editor ? Preferences.shared.editorZoom : Preferences.shared.previewZoom }
        set {
            if zoomPane == .editor { Preferences.shared.editorZoom = newValue }
            else { Preferences.shared.previewZoom = newValue }
        }
    }

    @objc func zoomInPane(_ sender: Any?) { paneZoom = ZoomLevel.larger(than: paneZoom) }
    @objc func zoomOutPane(_ sender: Any?) { paneZoom = ZoomLevel.smaller(than: paneZoom) }
    @objc func resetPaneZoom(_ sender: Any?) { paneZoom = 1 }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let paneName = zoomPane == .editor ? "Editor" : "Vorschau"
        switch item.action {
        case #selector(applyFormat(_:)):
            return editor.kind.allowsMarkdownFormatting
        case #selector(setViewMode(_:)):
            item.state = item.tag == content.mode.rawValue ? .on : .off
        case #selector(zoomInPane(_:)):
            item.title = "\(paneName) vergrößern"
            return paneZoom < ZoomLevel.range.upperBound - 0.001
        case #selector(zoomOutPane(_:)):
            item.title = "\(paneName) verkleinern"
            return paneZoom > ZoomLevel.range.lowerBound + 0.001
        case #selector(resetPaneZoom(_:)):
            item.title = "\(paneName): Originalgröße (\(ZoomLevel.percent(paneZoom)))"
            return abs(paneZoom - 1) > 0.001
        default:
            break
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
    static let headingItem = NSToolbarItem.Identifier("de.brendler.mark.heading")

    /// Gruppen der Formatierungsleiste.
    private static let formatGroups: [(id: NSToolbarItem.Identifier, label: String, actions: [FormatAction])] = [
        (.init("de.brendler.mark.group.inline"), "Auszeichnung", [.bold, .italic, .strikethrough, .inlineCode]),
        (.init("de.brendler.mark.group.insert"), "Einfügen", [.link, .image]),
        (.init("de.brendler.mark.group.block"), "Block", [.quote, .codeBlock]),
        (.init("de.brendler.mark.group.lists"), "Listen", [.bulletList, .numberedList, .checklist]),
        (.init("de.brendler.mark.group.structure"), "Struktur", [.table, .horizontalRule]),
    ]

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.formatGroups[0].id, Self.headingItem] + Self.formatGroups.dropFirst().map(\.id)
            + [.flexibleSpace, Self.viewModeItem]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        Self.formatGroups.map(\.id) + [Self.headingItem, Self.viewModeItem, .flexibleSpace, .space]
    }

    private func formatItem(_ action: FormatAction) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: .init("de.brendler.mark.format.\(action.rawValue)"))
        item.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: action.title)
        item.label = action.title
        item.paletteLabel = action.title
        let shortcut = action.shortcutDescription
        item.toolTip = shortcut.isEmpty ? action.title : "\(action.title) (\(shortcut))"
        item.tag = action.rawValue
        item.action = #selector(MarkTextView.applyFormat(_:))
        item.isBordered = true
        return item
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier identifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        if let group = Self.formatGroups.first(where: { $0.id == identifier }) {
            let item = NSToolbarItemGroup(itemIdentifier: identifier)
            item.subitems = group.actions.map(formatItem)
            item.label = group.label
            item.paletteLabel = group.label
            return item
        }
        switch identifier {
        case Self.headingItem:
            let item = NSMenuToolbarItem(itemIdentifier: identifier)
            item.image = NSImage(systemSymbolName: "textformat.size", accessibilityDescription: "Überschrift")
            item.label = "Überschrift"
            item.paletteLabel = "Überschrift"
            item.toolTip = "Überschrift (⌥⌘1 … ⌥⌘6, Text: ⌥⌘0)"
            let menu = NSMenu(title: "Überschrift")
            for action in FormatAction.headings {
                let entry = action.menuItem()
                entry.keyEquivalent = ""
                entry.image = nil
                menu.addItem(entry)
            }
            item.menu = menu
            item.showsIndicator = true
            return item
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
            group.controlRepresentation = .expanded
            group.visibilityPriority = .high
            viewModeGroup = group
            return group
        default:
            return nil
        }
    }
}
