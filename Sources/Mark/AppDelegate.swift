import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    static let projectURL = URL(string: "https://github.com/Etschmia/MarkMac")!

    func applicationWillFinishLaunching(_ notification: Notification) {
        Preferences.shared.applyAppearance()
        NSApp.mainMenu = MainMenu.build()
        // Tabs: „Bevorzugt" folgt der Systemeinstellung, die Tab-Befehle sind immer im Fenstermenü.
        NSWindow.allowsAutomaticWindowTabbing = true
        TabCoordinator.shared.start()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        DiagnosticSnapshot.scheduleIfRequested()
        DemoRecorder.startIfRequested()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        true
    }

    // MARK: Aktionen

    @objc func showSettings(_ sender: Any?) {
        SettingsWindowController.shared.show()
    }

    @objc func toggleStatusBar(_ sender: Any?) {
        StatusBarSetting.isVisible.toggle()
    }

    @objc func setAppearanceSetting(_ sender: Any?) {
        guard let item = sender as? NSMenuItem, let setting = AppearanceSetting(rawValue: item.tag) else { return }
        Preferences.shared.appearance = setting
    }

    @objc func setTabPlacement(_ sender: Any?) {
        guard let item = sender as? NSMenuItem, let placement = TabPlacement(rawValue: item.tag) else { return }
        Preferences.shared.tabPlacement = placement
    }

    /// „Hilfe › Markdown-Kurzreferenz": öffnet die mitgelieferte Übersicht als neues Dokument.
    @objc func showQuickReference(_ sender: Any?) {
        guard let url = Bundle.main.url(forResource: "Kurzreferenz", withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8),
              let controller = NSDocumentController.shared as? MarkDocumentController
        else { return NSSound.beep() }
        controller.openDraft(text: text, name: "Markdown-Kurzreferenz", markEdited: false)
    }

    @objc func openProjectPage(_ sender: Any?) {
        NSWorkspace.shared.open(Self.projectURL)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(setAppearanceSetting(_:)) {
            item.state = item.tag == Preferences.shared.appearance.rawValue ? .on : .off
        }
        if item.action == #selector(setTabPlacement(_:)) {
            item.state = item.tag == Preferences.shared.tabPlacement.rawValue ? .on : .off
        }
        if item.action == #selector(toggleStatusBar(_:)) {
            item.title = StatusBarSetting.isVisible ? "Statusleiste ausblenden" : "Statusleiste einblenden"
        }
        return true
    }
}
