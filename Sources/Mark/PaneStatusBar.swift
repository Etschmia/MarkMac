import AppKit

/// Welcher Bereich eines Fensters gezoomt wird.
enum ZoomPane {
    case editor, preview

    var zoom: Double {
        get { self == .editor ? Preferences.shared.editorZoom : Preferences.shared.previewZoom }
        nonmutating set {
            if self == .editor { Preferences.shared.editorZoom = newValue }
            else { Preferences.shared.previewZoom = newValue }
        }
    }

    var changeNotification: Notification.Name {
        self == .editor ? Preferences.editorZoomDidChange : Preferences.previewZoomDidChange
    }

    var title: String { self == .editor ? "Editor" : "Vorschau" }
}

/// Bereich mit schmaler Statusleiste darunter (wie die Leiste im Finder):
/// rechts ein kleiner Zoom-Regler und die Prozentzahl mit Menü der Zoomstufen.
final class PaneContainerViewController: NSViewController {
    let content: NSViewController
    let pane: ZoomPane
    private let statusBar: PaneStatusBar
    private var statusHeight: NSLayoutConstraint!

    init(content: NSViewController, pane: ZoomPane) {
        self.content = content
        self.pane = pane
        statusBar = PaneStatusBar(pane: pane)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) wird nicht verwendet") }

    override func loadView() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 550, height: 760))
        addChild(content)
        let inner = content.view
        inner.translatesAutoresizingMaskIntoConstraints = false
        statusBar.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(inner)
        container.addSubview(statusBar)
        statusHeight = statusBar.heightAnchor.constraint(equalToConstant: PaneStatusBar.height)
        NSLayoutConstraint.activate([
            inner.topAnchor.constraint(equalTo: container.topAnchor),
            inner.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            inner.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            inner.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            statusBar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            statusHeight,
        ])
        view = container
        applyVisibility()
        NotificationCenter.default.addObserver(
            self, selector: #selector(visibilityDidChange),
            name: StatusBarSetting.didChange, object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func visibilityDidChange() { applyVisibility() }

    private func applyVisibility() {
        let visible = StatusBarSetting.isVisible
        statusBar.isHidden = !visible
        statusHeight.constant = visible ? PaneStatusBar.height : 0
    }
}

/// Ob die Statusleisten sichtbar sind (gilt für alle Fenster, gespeichert).
enum StatusBarSetting {
    static let key = "MarkShowStatusBar"
    static let didChange = Notification.Name("MarkStatusBarVisibilityDidChange")

    static var isVisible: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: key)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }
}

final class PaneStatusBar: NSView {
    static let height: CGFloat = 26

    private let pane: ZoomPane
    private let slider = NSSlider()
    private let percentButton = NSButton()
    private let zoomMenu = NSMenu(title: "Zoom")
    private static let menuSteps: [Double] = [0.5, 0.75, 0.9, 1.0, 1.1, 1.25, 1.5, 2.0, 2.5, 3.0]

    init(pane: ZoomPane) {
        self.pane = pane
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: Self.height))
        wantsLayer = true

        // Regler logarithmisch: 50 % … 300 % mit 100 % deutlich links der Mitte, aber
        // gleichmäßig für Vergrößern und Verkleinern.
        slider.minValue = log2(ZoomLevel.range.lowerBound)
        slider.maxValue = log2(ZoomLevel.range.upperBound)
        slider.controlSize = .small
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(sliderChanged(_:))
        slider.toolTip = "\(pane.title) zoomen"
        slider.setAccessibilityLabel("\(pane.title)-Zoom")

        percentButton.isBordered = false
        percentButton.controlSize = .small
        percentButton.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        percentButton.contentTintColor = .secondaryLabelColor
        percentButton.alignment = .right
        percentButton.target = self
        percentButton.action = #selector(showZoomMenu(_:))
        percentButton.toolTip = "Zoomstufe wählen"
        percentButton.setAccessibilityLabel("\(pane.title)-Zoomstufe")

        let smaller = Self.symbolView("textformat.size.smaller")
        let larger = Self.symbolView("textformat.size.larger")
        let stack = NSStackView(views: [smaller, slider, larger, percentButton])
        stack.orientation = .horizontal
        stack.spacing = 6
        stack.setCustomSpacing(8, after: larger)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            slider.widthAnchor.constraint(equalToConstant: 96),
            percentButton.widthAnchor.constraint(equalToConstant: 44),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 10),
        ])

        update()
        NotificationCenter.default.addObserver(self, selector: #selector(update), name: pane.changeNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) wird nicht verwendet") }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private static func symbolView(_ name: String) -> NSImageView {
        let view = NSImageView(image: NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage())
        view.symbolConfiguration = .init(pointSize: 11, weight: .regular)
        view.contentTintColor = .secondaryLabelColor
        return view
    }

    @objc private func update() {
        let zoom = pane.zoom
        slider.doubleValue = log2(zoom)
        percentButton.title = ZoomLevel.percent(zoom)
    }

    @objc private func sliderChanged(_ sender: NSSlider) {
        var zoom = pow(2, sender.doubleValue)
        // In der Nähe von 100 % einrasten.
        if abs(zoom - 1) < 0.04 { zoom = 1 }
        zoom = (zoom * 100).rounded() / 100
        pane.zoom = zoom
        percentButton.title = ZoomLevel.percent(zoom)
    }

    @objc private func showZoomMenu(_ sender: NSButton) {
        zoomMenu.removeAllItems()
        let current = pane.zoom
        var selected: NSMenuItem?
        for step in Self.menuSteps {
            let item = NSMenuItem(title: ZoomLevel.percent(step), action: #selector(chooseStep(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = step
            item.state = abs(step - current) < 0.001 ? .on : .off
            if item.state == .on { selected = item }
            zoomMenu.addItem(item)
        }
        zoomMenu.addItem(.separator())
        let reset = NSMenuItem(title: "Originalgröße", action: #selector(chooseStep(_:)), keyEquivalent: "")
        reset.target = self
        reset.representedObject = 1.0
        zoomMenu.addItem(reset)
        // Wie ein Einblendmenü: die aktuelle Stufe liegt über der Prozentzahl.
        zoomMenu.font = .menuFont(ofSize: NSFont.smallSystemFontSize)
        zoomMenu.popUp(positioning: selected ?? zoomMenu.items.first, at: NSPoint(x: 0, y: sender.bounds.height - 2), in: sender)
    }

    @objc private func chooseStep(_ sender: NSMenuItem) {
        guard let step = sender.representedObject as? Double else { return }
        pane.zoom = step
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.color(.surface).setFill()
        bounds.fill()
        Theme.color(.border).setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    }

    override var isFlipped: Bool { false }
}
