import AppKit

/// Die Tabs eines Fensters als Liste. Jeder Tab ist ein eigenes `NSWindow` und hat seine eigene
/// Seitenleiste; alle zeigen dieselbe Gruppe. Einträge lassen sich umsortieren, in die Seitenleiste
/// eines anderen Fensters ziehen oder als neues Fenster herauslösen.
final class TabSidebarController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate, NSMenuItemValidation {
    private struct Entry: Equatable {
        let window: ObjectIdentifier
        let title: String
        let path: String?
        let isEdited: Bool
    }

    private static let dragType = NSPasteboard.PasteboardType("de.brendler.mark.tab")
    /// Der gerade gezogene Tab. Ziehen geht nur innerhalb von Mark, die Zwischenablage dient nur als Signal.
    private static weak var draggedWindow: NSWindow?

    private let tableView = SidebarTableView()
    private let scrollView = NSScrollView()
    private var entries: [Entry] = []
    /// Nur schwach: Jedes Fenster hält seine Seitenleiste, starke Verweise auf das eigene oder auf
    /// andere Tabs hielten geschlossene Fenster samt Editor im Speicher.
    private final class WeakWindow {
        weak var window: NSWindow?
        init(_ window: NSWindow) { self.window = window }
    }
    private var windows: [WeakWindow] = []
    private weak var current: NSWindow?

    private func window(at row: Int) -> NSWindow? {
        windows.indices.contains(row) ? windows[row].window : nil
    }

    override func loadView() {
        let background = SidebarBackgroundView(frame: NSRect(x: 0, y: 0, width: 200, height: 760))

        let column = NSTableColumn(identifier: .init("tab"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .plain
        tableView.rowHeight = 28
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.backgroundColor = .clear
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.allowsEmptySelection = true
        // Der Tastaturfokus bleibt im Editor.
        tableView.refusesFirstResponder = true
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(rowClicked(_:))
        tableView.registerForDraggedTypes([Self.dragType])
        tableView.setDraggingSourceOperationMask(.move, forLocal: true)
        tableView.setDraggingSourceOperationMask([], forLocal: false)
        tableView.setAccessibilityLabel("Tabs")
        let menu = NSMenu(title: "Tab")
        menu.delegate = self
        tableView.menu = menu

        scrollView.documentView = tableView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)

        let add = NSButton(
            image: NSImage(systemSymbolName: "plus", accessibilityDescription: "Neuer Tab") ?? NSImage(),
            target: nil, action: #selector(NSResponder.newWindowForTab(_:))
        )
        add.isBordered = false
        add.contentTintColor = .secondaryLabelColor
        add.toolTip = "Neuer Tab (⌘T)"
        add.translatesAutoresizingMaskIntoConstraints = false

        background.addSubview(scrollView)
        background.addSubview(add)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: background.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: add.topAnchor),
            add.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 8),
            add.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            add.heightAnchor.constraint(equalToConstant: PaneStatusBar.height),
            add.widthAnchor.constraint(equalToConstant: 26),
        ])
        view = background
    }

    // MARK: Stand übernehmen

    /// Vergleicht mit der Tab-Gruppe und lädt nur bei Änderungen neu. Wird sehr oft aufgerufen.
    func reloadIfNeeded(selecting window: NSWindow? = nil) {
        guard Preferences.shared.tabPlacement != .top, isViewLoaded, let own = view.window else { return }
        // Nicht `tabGroup`: Der Zugriff legt vor dem ersten Anzeigen eine eigene Gruppe an, und
        // AppKit nimmt das Fenster dann nicht mehr von selbst als Tab in ein bestehendes auf.
        let newWindows = own.tabbedWindows ?? [own]
        let newEntries = newWindows.map {
            let document = $0.windowController?.document as? NSDocument
            // Nicht `NSWindow.isDocumentEdited`: Das setzt AppKit bei automatischem Sichern nicht.
            return Entry(window: ObjectIdentifier($0), title: $0.title,
                         path: (document?.fileURL?.path as NSString?)?.abbreviatingWithTildeInPath,
                         isEdited: document?.isDocumentEdited ?? false)
        }
        // Die eigene Seitenleiste ist nur zu sehen, wenn das eigene Fenster der aktive Tab ist.
        let newCurrent = window ?? own
        // Auch die Fenster selbst vergleichen: Ein neues kann die Adresse eines geschlossenen haben.
        let contentChanged = newEntries != entries || !windows.elementsEqual(newWindows) { $0.window === $1 }
        guard contentChanged || newCurrent !== current else { return }
        entries = newEntries
        windows = newWindows.map(WeakWindow.init)
        current = newCurrent
        if contentChanged { tableView.reloadData() }
        if let row = newWindows.firstIndex(where: { $0 === newCurrent }) {
            tableView.selectRowIndexes([row], byExtendingSelection: false)
            tableView.scrollRowToVisible(row)
        }
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        reloadIfNeeded()
    }

    // MARK: Bedienung

    @objc private func rowClicked(_ sender: Any?) {
        guard let window = window(at: tableView.clickedRow) else { return }
        if window !== view.window { TabCoordinator.shared.select(window) }
    }

    private func close(_ window: NSWindow) {
        // Eine Rückfrage zu ungesicherten Änderungen braucht das sichtbare Fenster.
        // Entwürfe fragen immer nach, Dateien sichert macOS still – außer in den Systemeinstellungen
        // ist eingeschaltet, dass beim Schließen gefragt wird.
        if let document = window.windowController?.document as? NSDocument, document.isDocumentEdited,
           document.fileURL == nil || UserDefaults.standard.bool(forKey: "NSCloseAlwaysConfirmsChanges") {
            TabCoordinator.shared.select(window)
        }
        window.performClose(nil)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let window = window(at: tableView.clickedRow) else { return }
        for (title, action) in [("Tab schließen", #selector(closeFromMenu(_:))), ("Tab in neues Fenster bewegen", #selector(detachFromMenu(_:)))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = WeakWindow(window)
            menu.addItem(item)
        }
    }

    @objc private func closeFromMenu(_ sender: NSMenuItem) {
        if let window = (sender.representedObject as? WeakWindow)?.window { close(window) }
    }

    @objc private func detachFromMenu(_ sender: NSMenuItem) {
        guard let window = (sender.representedObject as? WeakWindow)?.window, let frame = view.window?.frame else { return }
        TabCoordinator.shared.detach(window, at: NSPoint(x: frame.minX + 106, y: frame.maxY - 46))
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        // Ein einzelner Tab ist schon ein eigenes Fenster.
        item.action != #selector(detachFromMenu(_:)) || windows.count > 1
    }

    // MARK: Tabelle

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { SidebarRowView() }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("tabCell")
        let cell = tableView.makeView(withIdentifier: id, owner: nil) as? SidebarTabCell ?? SidebarTabCell()
        cell.identifier = id
        let entry = entries[row]
        let window = window(at: row)
        cell.configure(title: entry.title, path: entry.path, isEdited: entry.isEdited) { [weak self, weak window] in
            if let window { self?.close(window) }
        }
        return cell
    }

    /// Ausgewählt ist immer der aktive Tab; ein Klick wechselt erst beim Loslassen (`rowClicked`),
    /// damit sich auch andere Tabs ziehen lassen.
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

    // MARK: Ziehen

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        let item = NSPasteboardItem()
        item.setString(entries[row].title, forType: Self.dragType)
        return item
    }

    func tableView(
        _ tableView: NSTableView, draggingSession session: NSDraggingSession,
        willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet
    ) {
        Self.draggedWindow = rowIndexes.first.flatMap(window(at:))
        session.animatesToStartingPositionsOnCancelOrFail = windows.count == 1
    }

    func tableView(
        _ tableView: NSTableView, validateDrop info: any NSDraggingInfo,
        proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation
    ) -> NSDragOperation {
        guard Self.draggedWindow != nil, info.draggingSource is NSTableView else { return [] }
        if operation == .on { tableView.setDropRow(row, dropOperation: .above) }
        return .move
    }

    func tableView(
        _ tableView: NSTableView, acceptDrop info: any NSDraggingInfo,
        row: Int, dropOperation: NSTableView.DropOperation
    ) -> Bool {
        guard let dragged = Self.draggedWindow, let own = view.window else { return false }
        // Erst nach dem Ende der Ziehsitzung umbauen: Die Quelle kann dabei verschwinden.
        DispatchQueue.main.async { TabCoordinator.shared.move(dragged, toGroupOf: own, at: row) }
        return true
    }

    func tableView(
        _ tableView: NSTableView, draggingSession session: NSDraggingSession,
        endedAt screenPoint: NSPoint, operation: NSDragOperation
    ) {
        defer { Self.draggedWindow = nil }
        // Außerhalb aller Mark-Fenster losgelassen: eigenes Fenster. Esc bricht ab.
        guard operation == [], let window = Self.draggedWindow,
              !CGEventSource.keyState(.combinedSessionState, key: 53),
              !NSApp.windows.contains(where: { $0.isVisible && $0.frame.contains(screenPoint) })
        else { return }
        DispatchQueue.main.async { TabCoordinator.shared.detach(window, at: screenPoint) }
    }
}

// MARK: - Ansichten

/// Klick auf einen inaktiven Tab in einem Hintergrundfenster soll sofort wirken.
private final class SidebarTableView: NSTableView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class SidebarBackgroundView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        Theme.color(.surface).setFill()
        bounds.fill()
    }
}

private final class SidebarRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        Theme.color(.background).setFill()
        Theme.color(.border).setStroke()
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 8.5, dy: 0.5), xRadius: 6, yRadius: 6)
        path.fill()
        path.stroke()
    }

    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
}

/// Der Punkt, mit dem macOS ungesicherte Änderungen kennzeichnet.
final class EditedDot: NSTextField {
    convenience init() {
        self.init(labelWithString: "●")
        font = .systemFont(ofSize: 10)
        textColor = .secondaryLabelColor
        toolTip = "Bearbeitet"
        setAccessibilityLabel("Bearbeitet")
    }
}

private final class SidebarTabCell: NSTableCellView {
    private let label = NSTextField(labelWithString: "")
    private let closeButton = NSButton()
    private let editedDot = EditedDot()
    private var onClose: (() -> Void)?
    private var isHovered = false { didSet { updateButtons() } }
    private var isEdited = false

    init() {
        super.init(frame: .zero)
        label.lineBreakMode = .byTruncatingMiddle
        label.font = .systemFont(ofSize: NSFont.systemFontSize)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textField = label

        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Tab schließen")
        closeButton.symbolConfiguration = .init(pointSize: 9, weight: .medium)
        closeButton.isBordered = false
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.toolTip = "Tab schließen"
        closeButton.target = self
        closeButton.action = #selector(closeClicked)

        for view in [label, closeButton, editedDot] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: closeButton.leadingAnchor, constant: -2),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -13),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 18),
            closeButton.heightAnchor.constraint(equalToConstant: 18),
            editedDot.centerXAnchor.constraint(equalTo: closeButton.centerXAnchor),
            editedDot.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        updateButtons()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) wird nicht verwendet") }

    func configure(title: String, path: String?, isEdited: Bool, onClose: @escaping () -> Void) {
        label.stringValue = title
        toolTip = (path ?? title) + (isEdited ? " – Bearbeitet" : "")
        self.isEdited = isEdited
        self.onClose = onClose
        updateButtons()
    }

    private func updateButtons() {
        closeButton.isHidden = !isHovered
        editedDot.isHidden = isHovered || !isEdited
    }

    @objc private func closeClicked() { onClose?() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        // Nach dem Schließen rückt ein anderer Tab unter den Zeiger, ohne dass ein Ereignis kommt.
        if let window { isHovered = bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) }
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
}
