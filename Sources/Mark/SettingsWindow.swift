import AppKit
import SwiftUI

/// „Einstellungen …" (⌘,): ein kleines SwiftUI-Formular. Die Werte landen über
/// `@AppStorage` direkt in den UserDefaults; `Preferences` meldet sie an die Fenster weiter.
struct SettingsView: View {
    @AppStorage(Preferences.Key.appearance) private var appearance = AppearanceSetting.system.rawValue
    @AppStorage(ViewMode.defaultsKey) private var viewMode = ViewMode.split.rawValue
    @AppStorage(Preferences.Key.tabPlacement) private var tabPlacement = TabPlacement.top.rawValue
    @AppStorage(Preferences.Key.editorZoom) private var editorZoom = 1.0
    @AppStorage(Preferences.Key.previewZoom) private var previewZoom = 1.0

    var body: some View {
        Form {
            Section {
                Picker("Erscheinungsbild", selection: $appearance) {
                    ForEach(AppearanceSetting.allCases, id: \.rawValue) { setting in
                        Text(setting.title).tag(setting.rawValue)
                    }
                }
                Picker("Ansicht für neue Fenster", selection: $viewMode) {
                    ForEach(ViewMode.allCases, id: \.rawValue) { mode in
                        Text(mode.title).tag(mode.rawValue)
                    }
                }
                Picker("Tabs", selection: $tabPlacement) {
                    ForEach(TabPlacement.allCases, id: \.rawValue) { placement in
                        Text(placement.title).tag(placement.rawValue)
                    }
                }
            }
            Section {
                zoomRow("Editor", value: $editorZoom)
                zoomRow("Vorschau", value: $previewZoom)
            } header: {
                Text("Zoom")
            } footer: {
                Text("⌘+ und ⌘− vergrößern bzw. verkleinern den Bereich, in dem du gerade arbeitest; ⌘0 setzt ihn zurück. Auf dem Trackpad geht es auch mit zwei Fingern.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func zoomRow(_ title: String, value: Binding<Double>) -> some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                Slider(value: value, in: ZoomLevel.range)
                    .frame(width: 180)
                Text(ZoomLevel.percent(value.wrappedValue))
                    .monospacedDigit()
                    .frame(width: 48, alignment: .trailing)
                Button("100 %") { value.wrappedValue = 1 }
                    .disabled(abs(value.wrappedValue - 1) < 0.001)
            }
        }
    }
}

final class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()

    private init() {
        let hosting = NSHostingController(rootView: SettingsView())
        hosting.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: hosting)
        window.title = "Einstellungen"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) wird nicht verwendet") }

    func show() {
        if window?.isVisible != true { window?.center() }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}
