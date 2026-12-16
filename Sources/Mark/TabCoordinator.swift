import AppKit

/// Wo die Tabs eines Fensters erscheinen (gilt für alle Fenster, gespeichert).
enum TabPlacement: Int, CaseIterable {
    case top = 0, left = 1, right = 2

    var title: String {
        switch self {
        case .top: "Oben"
        case .left: "In linker Seitenleiste"
        case .right: "In rechter Seitenleiste"
        }
    }
}

/// Dokumentfenster. Tabs sind native Fenster-Tabs von AppKit; mit den Tabs in der Seitenleiste
/// wird nur deren Leiste ausgeblendet. Gruppen, Tastenkürzel, Vollbild und Wiederherstellung
/// bleiben damit die des Systems.
final class MarkWindow: NSWindow {
    /// AppKit hängt die Tab-Leiste über diese Methoden unten an die Titelleiste.
    override func addTitlebarAccessoryViewController(_ child: NSTitlebarAccessoryViewController) {
        super.addTitlebarAccessoryViewController(child)
        applyTabBarVisibility()
    }

    override func insertTitlebarAccessoryViewController(_ child: NSTitlebarAccessoryViewController, at index: Int) {
        super.insertTitlebarAccessoryViewController(child, at: index)
        applyTabBarVisibility()
    }

    /// Mark selbst nutzt kein Zubehör am unteren Rand, es ist also immer die Tab-Leiste.
    func applyTabBarVisibility() {
        let hidden = Preferences.shared.tabPlacement != .top
        for accessory in titlebarAccessoryViewControllers
        where accessory.layoutAttribute == .bottom && accessory.isHidden != hidden {
            accessory.isHidden = hidden
        }
    }

    /// Bereich der sichtbaren Tab-Leiste in Bildschirmkoordinaten.
    var tabBarScreenRect: NSRect? {
        guard let bar = titlebarAccessoryViewControllers.first(where: { $0.layoutAttribute == .bottom }),
              !bar.isHidden, bar.view.window === self else { return nil }
        return convertToScreen(bar.view.convert(bar.view.bounds, to: nil))
    }

    // MARK: Tab-Leiste bei nur einem Tab

    /// „Tab-Leiste ein-/ausblenden“ im Menü: die Wahl des Nutzers merken.
    override func toggleTabBar(_ sender: Any?) {
        super.toggleTabBar(sender)
        TabCoordinator.shared.userDidSetTabBar(visible: tabGroup?.isTabBarVisible ?? false)
    }

    func setTabBarVisible(_ visible: Bool) {
        guard let tabGroup, tabGroup.windows.count == 1, tabGroup.isTabBarVisible != visible else { return }
        super.toggleTabBar(nil)
    }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let valid = super.validateMenuItem(item)
        if item.action == #selector(toggleTabBar(_:)) { return valid && Preferences.shared.tabPlacement == .top }
        return valid
    }
}

/// Hält Tab-Leisten und Seitenleisten aller Dokumentfenster auf dem aktuellen Stand und
/// verschiebt Tabs zwischen Fenstern.
final class TabCoordinator: NSObject {
    static let shared = TabCoordinator()

    private var updateScheduled = false
    private var tabDrag: TabDrag?

    func start() {
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            self?.trackTabDrag(event)
            return event
        }
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.willCloseNotification] {
            center.addObserver(self, selector: #selector(windowsDidChange(_:)), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(placementDidChange), name: Preferences.tabPlacementDidChange, object: nil)
    }

    static var controllers: [DocumentWindowController] {
        NSApp.windows.compactMap { $0.windowController as? DocumentWindowController }
    }

    @objc private func windowsDidChange(_ note: Notification) {
        guard note.object is MarkWindow else { return }
        scheduleUpdate()
    }

    @objc private func placementDidChange() {
        for controller in Self.controllers {
            controller.root.applyTabPlacement()
            (controller.window as? MarkWindow)?.applyTabBarVisibility()
        }
        update()
    }

    private func scheduleUpdate(after delay: TimeInterval = 0) {
        guard !updateScheduled else { return }
        updateScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.updateScheduled = false
            // Während ein Tab gezogen wird, darf sich keine Leiste unter dem Mauszeiger ändern.
            if NSEvent.pressedMouseButtons != 0 { return self.scheduleUpdate(after: 0.15) }
            self.update()
        }
    }

    private func update() {
        updateTabBars()
        for controller in Self.controllers { controller.updateEditedMark() }
        refreshDragRegion()
    }

    /// Ein Dokument wurde geändert oder gesichert: den Bearbeitet-Punkt an allen Tabs nachführen.
    func editedStateDidChange() {
        DispatchQueue.main.async {
            for controller in Self.controllers { controller.updateEditedMark() }
        }
    }

    /// Wandert ein Tab in ein anderes Fenster, hält AppKit die Tab-Leiste dort weiter für
    /// Titelleiste: Beim nächsten Ziehen eines Tabs käme das ganze Fenster mit. Das Umschalten
    /// von `isMovable` lässt den verschiebbaren Bereich neu berechnen.
    private func refreshDragRegion() {
        guard let window = NSApp.keyWindow as? MarkWindow, window.tabBarScreenRect != nil else { return }
        window.isMovable = false
        window.isMovable = true
    }

    // MARK: Tab-Leiste bei nur einem Tab

    /// Ausdrückliche Wahl des Nutzers; `nil` heißt automatisch.
    private var tabBarChoice: Bool? {
        get { UserDefaults.standard.object(forKey: "MarkShowTabBar") as? Bool }
        set { UserDefaults.standard.set(newValue, forKey: "MarkShowTabBar") }
    }

    private var tabGroupCount: Int {
        Set(Self.controllers.compactMap(\.window).filter { $0.isVisible || $0.isMiniaturized }
            .map { $0.tabGroup.map(ObjectIdentifier.init) ?? ObjectIdentifier($0) }).count
    }

    /// Ein Fenster mit einem Tab zeigt normalerweise keine Tab-Leiste. Dann ließe sich dieser Tab
    /// nicht in ein anderes Fenster ziehen und das Fenster wäre auch kein Ziel. Sobald es mehrere
    /// Fenster gibt, zeigen sie deshalb alle ihre Leiste.
    private func updateTabBars() {
        guard Preferences.shared.tabPlacement == .top else { return }
        let visible = tabBarChoice ?? (tabGroupCount > 1)
        for controller in Self.controllers {
            guard let window = controller.window as? MarkWindow, window.isVisible else { continue }
            window.setTabBarVisible(visible)
        }
    }

    func userDidSetTabBar(visible: Bool) {
        tabBarChoice = visible == (tabGroupCount > 1) ? nil : visible
        scheduleUpdate()
    }

    // MARK: Ziehen in der nativen Tab-Leiste

    /// Ein Zug, der in einer Tab-Leiste begonnen hat.
    private struct TabDrag {
        let source: NSWindow
        let start: NSPoint
        var moves = 0
        /// Der gezogene Tab; steht fest, sobald AppKit die erste Bewegung verarbeitet hat.
        var tab: NSWindow?
    }

    /// AppKit nimmt einen Tab aus einem anderen Fenster nur an der ersten Stelle der Leiste an; an
    /// jeder anderen zeigt es ihn zwar beim Schweben, lässt ihn beim Loslassen aber zurückspringen
    /// (macOS 27.2, auch in einer App ohne eigenen Code). Dann holt Mark das Verschieben nach.
    private func trackTabDrag(_ event: NSEvent) {
        let mouse = NSEvent.mouseLocation
        switch event.type {
        case .leftMouseDown:
            tabDrag = nil
            if let window = event.window as? MarkWindow, window.tabBarScreenRect?.contains(mouse) == true {
                tabDrag = TabDrag(source: window, start: mouse)
            }
        case .leftMouseDragged:
            guard var drag = tabDrag else { return }
            drag.moves += 1
            if drag.moves == 1, abs(mouse.y - drag.start.y) > 20 {
                // Schon herausgelöst, bevor der gezogene Tab ausgewählt war: nicht raten.
                tabDrag = nil
                return
            }
            // Die erste Bewegung wählt den gezogenen Tab aus, später rückt ein Nachbar nach.
            if drag.moves == 2 { drag.tab = drag.source.tabGroup?.selectedWindow ?? drag.source }
            tabDrag = drag
        case .leftMouseUp:
            defer { tabDrag = nil }
            guard let tab = tabDrag?.tab, let target = dropTarget(at: mouse, for: tab),
                  let bar = target.tabBarScreenRect, bar.contains(mouse), let group = target.tabGroup else { return }
            // Beim Schweben teilen sich die vorhandenen Tabs und der neue die Leiste gleichmäßig.
            let count = group.windows.count
            let index = min(count, Int((mouse.x - bar.minX) / bar.width * CGFloat(count + 1)))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard !group.windows.contains(tab), group.windows.contains(target), tab.isVisible else { return }
                self?.move(tab, toGroupOf: target, at: index)
            }
        default:
            break
        }
    }

    /// Das Dokumentfenster unter dem gezogenen Tab, sofern es nicht dessen eigenes ist.
    private func dropTarget(at mouse: NSPoint, for tab: NSWindow) -> MarkWindow? {
        // Den schwebenden Tab zeigt AppKit in einem eigenen Fenster; nach einem Abbruch mit esc fehlt es.
        guard NSApp.windows.contains(where: { !($0 is MarkWindow) && $0.isVisible && $0.frame.contains(mouse) })
        else { return nil }
        var number = 0
        while true {
            number = NSWindow.windowNumber(at: mouse, belowWindowWithWindowNumber: number)
            // Fenster anderer Programme verdecken die Leiste.
            guard number > 0, let window = NSApp.window(withWindowNumber: number) else { return nil }
            guard let window = window as? MarkWindow else { continue }
            let siblings = window.tabbedWindows ?? [window]
            if !siblings.contains(tab) { return window }
            // Ein Fenster, dessen einziger Tab gezogen wird, ist währenddessen unsichtbar.
            if siblings.count > 1 { return nil }
        }
    }

    // MARK: Tabs verschieben

    /// Verschiebt den Tab `window` in die Gruppe von `target` an Position `index`.
    /// War es der letzte Tab seines Fensters, verschwindet dieses Fenster damit.
    func move(_ window: NSWindow, toGroupOf target: NSWindow, at index: Int) {
        guard let group = target.tabGroup else { return }
        var index = index
        if let current = group.windows.firstIndex(of: window) {
            if index > current { index -= 1 }
            guard index != current else { return }
        }
        // Immer erst lösen: `insertWindow` verschiebt innerhalb derselben Gruppe nicht.
        window.tabGroup?.removeWindow(window)
        group.insertWindow(window, at: min(max(0, index), group.windows.count))
        select(window)
        update()
    }

    /// Löst einen Tab aus seinem Fenster und zeigt ihn als eigenes Fenster an `point`.
    func detach(_ window: NSWindow, at point: NSPoint) {
        guard (window.tabGroup?.windows.count ?? 1) > 1 else { return }
        window.tabGroup?.removeWindow(window)
        window.setFrameTopLeftPoint(NSPoint(x: point.x - 80, y: point.y + 20))
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
            window.setFrame(window.constrainFrameRect(window.frame, to: screen), display: false)
        }
        select(window)
        update()
    }

    func select(_ window: NSWindow) {
        // Schon vor dem Wechsel aktualisieren, sonst blitzt kurz der alte Stand auf.
        (window.windowController as? DocumentWindowController)?.root.sidebar.reloadIfNeeded(selecting: window)
        window.makeKeyAndOrderFront(nil)
    }
}
