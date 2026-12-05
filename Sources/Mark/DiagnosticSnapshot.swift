import AppKit
import WebKit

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
            Task { @MainActor in
                let dir = URL(fileURLWithPath: path)
                if let typed = ProcessInfo.processInfo.environment["MARK_SNAPSHOT_TYPE"] {
                    for case let controller as DocumentWindowController in NSApp.windows.map(\.windowController) {
                        let tv = controller.editor.textView!
                        tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
                        for ch in typed.replacingOccurrences(of: "\\n", with: "\n") {
                            tv.insertText(String(ch), replacementRange: tv.selectedRange())
                        }
                    }
                    try? await Task.sleep(for: .milliseconds(800))
                }
                if let line = Double(ProcessInfo.processInfo.environment["MARK_SNAPSHOT_SCROLL_LINE"] ?? "") {
                    for case let controller as DocumentWindowController in NSApp.windows.map(\.windowController) {
                        controller.editor.scroll(toLine: line)
                        controller.content.preview.scroll(toLine: controller.editor.topLine())
                    }
                    try? await Task.sleep(for: .milliseconds(600))
                }
                let previewReport = await snapshotPreviews(to: dir)
                write(to: dir, extra: previewReport)
            }
        }
    }

    /// WebView-Inhalte lassen sich nicht per cacheDisplay abbilden, daher takeSnapshot.
    @MainActor
    static func snapshotPreviews(to dir: URL) async -> String {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var report = "Vorschauen:\n"
        var i = 0
        for window in NSApp.windows where window.isVisible {
            guard let controller = window.windowController as? DocumentWindowController,
                  let web = controller.content.preview.webView else { continue }
            i += 1
            let probe = """
            return JSON.stringify({
              mode: document.documentElement.className,
              base: document.getElementById('mark-base').href,
              blocks: document.querySelectorAll('#content [data-sourcepos]').length,
              hljs: document.querySelectorAll('code.hljs').length,
              mermaid: document.querySelectorAll('.mermaid-diagram svg').length,
              mermaidErrors: document.querySelectorAll('.mermaid-error').length,
              images: [...document.images].map(i => i.src + ' ' + (i.naturalWidth > 0 ? 'ok' : 'fehlt')),
              scrollY: Math.round(window.scrollY),
              previewTopLine: Mark.lineAtTop().toFixed(2),
              lastHeading: [...document.querySelectorAll('h1,h2,h3')].pop()?.textContent,
              hasMermaidLib: typeof window.mermaid,
              hasHljs: typeof window.hljs
            })
            """
            let info = (try? await web.callAsyncJavaScript(probe, contentWorld: .page)) as? String ?? "?"
            let sv = controller.editor.scrollView
            report += "  Geometrie: contentLayoutRect=\(window.contentLayoutRect) editorInsets=\(sv.contentInsets.top) clipBounds=\(sv.contentView.bounds) editorFrameInWindow=\(sv.convert(sv.bounds, to: nil)) webFrameInWindow=\(web.convert(web.bounds, to: nil)) previewSafeTop=\(controller.content.preview.view.safeAreaInsets.top)\n"
            report += "- \(window.title): Editor oben Zeile \(String(format: "%.2f", controller.editor.topLine())) | \(info)\n"
            if let image = try? await web.takeSnapshot(configuration: nil),
               let tiff = image.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: dir.appendingPathComponent("preview-\(i).png"))
            }
        }
        return report
    }

    static func write(to dir: URL, extra: String = "") {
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
        report += "\n" + extra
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
