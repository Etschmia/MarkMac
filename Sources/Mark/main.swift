import AppKit

// Beim Beenden merkt sich AppKit Fenster, Tabs und ungesicherte Entwürfe und stellt sie beim
// nächsten Start wieder her. Für Mark gilt das immer, auch wenn „Fenster beim Beenden eines
// Programms schließen“ in den Systemeinstellungen an ist (Vorgabe von macOS).
UserDefaults.standard.set(true, forKey: "NSQuitAlwaysKeepsWindows")

// Ohne Storyboard/XIB: Anwendung, Dokumentcontroller und Delegate von Hand aufsetzen.
// Der erste erzeugte NSDocumentController wird automatisch zu `NSDocumentController.shared`,
// daher muss unsere Unterklasse vor jedem Zugriff darauf entstehen.
let app = NSApplication.shared
_ = MarkDocumentController()
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.run()
