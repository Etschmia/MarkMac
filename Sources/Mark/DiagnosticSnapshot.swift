import AppKit

/// Entwicklerhilfe: Ist die Umgebungsvariable `MARK_SNAPSHOT_DIR` gesetzt, rendert Mark
/// kurz nach dem Start jedes Fenster als PNG in dieses Verzeichnis und schreibt einen
/// Textbericht (Fenster, Dokumente, Menüs). Braucht keine Bildschirmaufnahme-Rechte.
///
///   open -n -a Mark --env MARK_SNAPSHOT_DIR=/tmp/mark-snap Datei.md
enum DiagnosticSnapshot {
    static func scheduleIfRequested() {
        guard let path = ProcessInfo.processInfo.environment["MARK_SNAPSHOT_DIR"], !path.isEmpty else { return }
        let delay = Double(ProcessInfo.processInfo.environment["MARK_SNAPSHOT_DELAY"] ?? "") ?? 2.0
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            write(to: URL(fileURLWithPath: path))
        }
    }

    static func write(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var report = "Mark-Diagnose \(Date())\n\n"
        report += "Darstellung: \(NSApp.effectiveAppearance.name.rawValue)\n\n"
        report += "Dokumente:\n"
        for doc in NSDocumentController.shared.documents {
            report += "- \(doc.displayName ?? "?") | Typ: \(doc.fileType ?? "-") | Datei: \(doc.fileURL?.path ?? "(ungespeichert)") | geändert: \(doc.isDocumentEdited)\n"
            if let md = doc as? MarkdownDocument {
                report += "  Text: \(md.currentText.prefix(200).debugDescription)\n"
            }
        }
        report += "\nFenster:\n"
        for (i, window) in NSApp.windows.enumerated() where window.isVisible {
            let tabs = window.tabbedWindows?.count ?? 1
            report += "- [\(i)] \(window.title) | Rahmen: \(window.frame) | Tabs: \(tabs) | key: \(window.isKeyWindow)\n"
            if let image = snapshot(window) {
                let file = dir.appendingPathComponent("window-\(i).png")
                try? image.write(to: file)
            }
        }
        report += "\nMenüs:\n"
        for item in NSApp.mainMenu?.items ?? [] {
            report += "- \(item.title): " + (item.submenu?.items.map(describe) ?? []).joined(separator: " | ") + "\n"
        }
        try? report.write(to: dir.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
    }

    private static func describe(_ item: NSMenuItem) -> String {
        if item.isSeparatorItem { return "—" }
        var flags = ""
        if item.isHidden { flags += "·versteckt" }
        if item.isAlternate { flags += "·alt" }
        if item.submenu != nil { flags += "▸" }
        return item.title + flags
    }

    /// Rendert das ganze Fenster inklusive Titelleiste und Symbolleiste.
    private static func snapshot(_ window: NSWindow) -> Data? {
        guard let frameView = window.contentView?.superview else { return nil }
        let bounds = frameView.bounds
        guard let rep = frameView.bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        frameView.cacheDisplay(in: bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }
}
