import AppKit

// Ohne Storyboard/XIB: Anwendung, Dokumentcontroller und Delegate von Hand aufsetzen.
// Der erste erzeugte NSDocumentController wird automatisch zu `NSDocumentController.shared`,
// daher muss unsere Unterklasse vor jedem Zugriff darauf entstehen.
let app = NSApplication.shared
_ = MarkDocumentController()
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.run()
