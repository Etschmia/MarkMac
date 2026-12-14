import AppKit

/// Äußerer Rahmen eines Dokumentfensters: der Inhalt und, falls gewünscht, links oder rechts
/// davon die Seitenleiste mit den Tabs.
final class WindowRootController: NSSplitViewController {
    let content: DocumentContentController
    let sidebar = TabSidebarController()
    private var sidebarItem: NSSplitViewItem!
    private var needsWidth = false

    static let widthRange: ClosedRange<CGFloat> = 140...420

    init(content: DocumentContentController) {
        self.content = content
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) wird nicht verwendet") }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        splitView.isVertical = true
        splitView.dividerStyle = .thin

        addSplitViewItem(NSSplitViewItem(viewController: content))
        sidebarItem = NSSplitViewItem(viewController: sidebar)
        sidebarItem.minimumThickness = Self.widthRange.lowerBound
        sidebarItem.maximumThickness = Self.widthRange.upperBound
        sidebarItem.canCollapse = false
        // Beim Ändern der Fenstergröße behält die Seitenleiste ihre Breite.
        sidebarItem.holdingPriority = .defaultHigh
        applyTabPlacement()
        NotificationCenter.default.addObserver(
            self, selector: #selector(widthDidChange), name: Preferences.sidebarWidthDidChange, object: nil
        )
    }

    func applyTabPlacement() {
        guard isViewLoaded else { return }
        // Der Inhalt wird schmaler oder breiter: Editor und Vorschau im selben Verhältnis lassen.
        defer { content.resetDividerPosition() }
        if splitViewItems.contains(sidebarItem) { removeSplitViewItem(sidebarItem) }
        let placement = Preferences.shared.tabPlacement
        guard placement != .top else { return }
        insertSplitViewItem(sidebarItem, at: placement == .left ? 0 : 1)
        sidebar.reloadIfNeeded()
        needsWidth = true
        view.needsLayout = true
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        guard needsWidth, splitView.bounds.width > Self.widthRange.lowerBound, splitViewItems.count == 2 else { return }
        needsWidth = false
        applyWidth()
    }

    private func applyWidth() {
        guard splitViewItems.count == 2 else { return }
        let width = min(max(CGFloat(Preferences.shared.sidebarWidth), Self.widthRange.lowerBound), Self.widthRange.upperBound)
        guard abs(sidebar.view.frame.width - width) > 0.5 else { return }
        let left = Preferences.shared.tabPlacement == .left
        splitView.setPosition(left ? width : splitView.bounds.width - width - splitView.dividerThickness, ofDividerAt: 0)
    }

    @objc private func widthDidChange() {
        // Das Fenster, in dem gerade gezogen wird, hat die Breite schon.
        applyWidth()
    }

    override func splitViewDidResizeSubviews(_ notification: Notification) {
        super.splitViewDidResizeSubviews(notification)
        // Nur merken, wenn der Nutzer den Teiler zieht – nicht bei jeder Fensteränderung.
        guard notification.userInfo?["NSSplitViewDividerIndex"] != nil, NSApp.currentEvent?.type == .leftMouseDragged,
              splitViewItems.count == 2, view.window?.isKeyWindow == true else { return }
        Preferences.shared.sidebarWidth = Double(sidebar.view.frame.width)
    }
}
