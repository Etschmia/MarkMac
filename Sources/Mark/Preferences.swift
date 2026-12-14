import AppKit

/// Erscheinungsbild der App: dem System folgen oder Hell/Dunkel erzwingen.
enum AppearanceSetting: Int, CaseIterable {
    case system = 0, light = 1, dark = 2

    var title: String {
        switch self {
        case .system: "Wie System"
        case .light: "Hell"
        case .dark: "Dunkel"
        }
    }

    var appearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

/// Zoomstufen für Editor und Vorschau (Faktor 1 = 100 %).
enum ZoomLevel {
    static let range: ClosedRange<Double> = 0.5...3.0
    static let steps: [Double] = [0.5, 0.67, 0.75, 0.8, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]

    static func clamp(_ value: Double) -> Double {
        min(range.upperBound, max(range.lowerBound, value))
    }

    static func larger(than value: Double) -> Double {
        steps.first { $0 > value + 0.001 } ?? range.upperBound
    }

    static func smaller(than value: Double) -> Double {
        steps.last { $0 < value - 0.001 } ?? range.lowerBound
    }

    static func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded())) %"
    }
}

/// Einstellungen, gespeichert in den UserDefaults. Änderungen – auch aus dem
/// SwiftUI-Einstellungsfenster über `@AppStorage` – werden hier erkannt und gemeldet.
final class Preferences {
    static let shared = Preferences()

    enum Key {
        static let appearance = "MarkAppearance"
        static let editorZoom = "MarkEditorZoom"
        static let previewZoom = "MarkPreviewZoom"
        static let tabPlacement = "MarkTabPlacement"
        static let sidebarWidth = "MarkTabSidebarWidth"
    }

    static let editorZoomDidChange = Notification.Name("MarkEditorZoomDidChange")
    static let previewZoomDidChange = Notification.Name("MarkPreviewZoomDidChange")
    static let tabPlacementDidChange = Notification.Name("MarkTabPlacementDidChange")
    static let sidebarWidthDidChange = Notification.Name("MarkTabSidebarWidthDidChange")

    private let defaults = UserDefaults.standard
    private var lastAppearance: AppearanceSetting
    private var lastEditorZoom: Double
    private var lastPreviewZoom: Double
    private var lastTabPlacement: TabPlacement
    private var lastSidebarWidth: Double

    private init() {
        defaults.register(defaults: [Key.appearance: 0, Key.editorZoom: 1.0, Key.previewZoom: 1.0, Key.sidebarWidth: 200.0])
        lastAppearance = .system
        lastEditorZoom = 1
        lastPreviewZoom = 1
        lastTabPlacement = .top
        lastSidebarWidth = 0
        lastAppearance = appearance
        lastEditorZoom = editorZoom
        lastPreviewZoom = previewZoom
        lastTabPlacement = tabPlacement
        lastSidebarWidth = sidebarWidth
        NotificationCenter.default.addObserver(
            self, selector: #selector(defaultsDidChange), name: UserDefaults.didChangeNotification, object: defaults
        )
    }

    var appearance: AppearanceSetting {
        get { AppearanceSetting(rawValue: defaults.integer(forKey: Key.appearance)) ?? .system }
        set { defaults.set(newValue.rawValue, forKey: Key.appearance) }
    }

    var editorZoom: Double {
        get { ZoomLevel.clamp(defaults.double(forKey: Key.editorZoom)) }
        set { defaults.set(ZoomLevel.clamp(newValue), forKey: Key.editorZoom) }
    }

    var previewZoom: Double {
        get { ZoomLevel.clamp(defaults.double(forKey: Key.previewZoom)) }
        set { defaults.set(ZoomLevel.clamp(newValue), forKey: Key.previewZoom) }
    }

    /// Tabs oben in der Tab-Leiste oder in einer Seitenleiste.
    var tabPlacement: TabPlacement {
        get { TabPlacement(rawValue: defaults.integer(forKey: Key.tabPlacement)) ?? .top }
        set { defaults.set(newValue.rawValue, forKey: Key.tabPlacement) }
    }

    var sidebarWidth: Double {
        get { defaults.double(forKey: Key.sidebarWidth) }
        set { defaults.set(newValue, forKey: Key.sidebarWidth) }
    }

    /// Erscheinungsbild auf die ganze App anwenden (beim Start und nach Änderungen).
    func applyAppearance() {
        NSApp.appearance = appearance.appearance
    }

    @objc private func defaultsDidChange() {
        // Kann von beliebigen Threads kommen; Oberfläche nur im Hauptthread anfassen.
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.defaultsDidChange() }
            return
        }
        if appearance != lastAppearance {
            lastAppearance = appearance
            applyAppearance()
        }
        if editorZoom != lastEditorZoom {
            lastEditorZoom = editorZoom
            NotificationCenter.default.post(name: Self.editorZoomDidChange, object: self)
        }
        if previewZoom != lastPreviewZoom {
            lastPreviewZoom = previewZoom
            NotificationCenter.default.post(name: Self.previewZoomDidChange, object: self)
        }
        if tabPlacement != lastTabPlacement {
            lastTabPlacement = tabPlacement
            NotificationCenter.default.post(name: Self.tabPlacementDidChange, object: self)
        }
        if sidebarWidth != lastSidebarWidth {
            lastSidebarWidth = sidebarWidth
            NotificationCenter.default.post(name: Self.sidebarWidthDidChange, object: self)
        }
    }
}
