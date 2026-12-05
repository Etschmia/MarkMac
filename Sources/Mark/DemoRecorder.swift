import AppKit

/// Entwicklerhilfe für das Demo-GIF im README: Ist `MARK_DEMO_SCRIPT` gesetzt, spielt Mark
/// das Skript im Fenster der Datei `MARK_DEMO_FILE` ab und rendert dabei laufend Einzelbilder des
/// Fensters nach `MARK_DEMO_DIR`. Braucht keine Bildschirmaufnahme-Rechte. Am Ende stellt
/// Mark Zoom und Fenstergröße wieder her und beendet sich ohne zu sichern.
///
/// Skriptzeilen (Leerzeilen und `#…` werden übersprungen):
///   size 980 600          Inhaltsgröße des Fensters
///   zoom 1 1              Zoom für Editor und Vorschau
///   wait 1.5              Sekunden warten
///   type Text\n…          Text tippen (\n = Zeilenumbruch)
///   paste Text\n…         Text auf einmal einfügen wie aus der Zwischenablage
///   select Wort           letztes Vorkommen auswählen
///   caret end             Einfügemarke ans Ende
///   format 1              Formatbefehl (Tag aus FormatAction)
///   mode 2                Ansicht: 0 Editor, 1 geteilt, 2 Vorschau
///   scroll 12             Editor und Vorschau zu Zeile 12
@MainActor
enum DemoRecorder {
    private static var frameIndex = 0
    private static var recording = false
    private static var start = Date()
    private static var timestamps: [String] = []

    static func startIfRequested() {
        let env = ProcessInfo.processInfo.environment
        guard let scriptPath = env["MARK_DEMO_SCRIPT"], let dirPath = env["MARK_DEMO_DIR"],
              let filePath = env["MARK_DEMO_FILE"],
              let script = try? String(contentsOfFile: scriptPath, encoding: .utf8) else { return }
        let dir = URL(fileURLWithPath: dirPath)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fps = Double(env["MARK_DEMO_FPS"] ?? "") ?? 12
        let charDelay = Double(env["MARK_DEMO_CHAR_DELAY"] ?? "") ?? 0.045
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            guard let controller = NSApp.windows.lazy
                .compactMap({ $0.windowController as? DocumentWindowController })
                .first(where: { ($0.document as? NSDocument)?.fileURL?.standardizedFileURL.path
                    == URL(fileURLWithPath: filePath).standardizedFileURL.path }),
                  let window = controller.window
            else {
                try? "Fenster für \(filePath) nicht gefunden\n".write(
                    to: dir.appendingPathComponent("done.txt"), atomically: true, encoding: .utf8)
                return
            }
            window.isRestorable = false
            let frameKey = "NSWindow Frame \(DocumentWindowController.frameName)"
            let savedFrame = UserDefaults.standard.string(forKey: frameKey)
            let savedZoom = (Preferences.shared.editorZoom, Preferences.shared.previewZoom)
            let tv = controller.editor.textView!

            start = Date()
            recording = true
            let capture = Task { @MainActor in
                while recording {
                    captureFrame(window, to: dir)
                    try? await Task.sleep(for: .seconds(1 / fps))
                }
            }

            for raw in script.split(separator: "\n", omittingEmptySubsequences: false) {
                let line = raw.trimmingCharacters(in: .whitespaces)
                if line.isEmpty || line.hasPrefix("#") { continue }
                let command = line.prefix { $0 != " " }
                let argument = line.dropFirst(command.count).drop { $0 == " " }
                let numbers = argument.split(separator: " ").compactMap { Double($0) }
                switch command {
                case "size" where numbers.count == 2:
                    window.setContentSize(NSSize(width: numbers[0], height: numbers[1]))
                case "zoom" where numbers.count == 2:
                    Preferences.shared.editorZoom = numbers[0]
                    Preferences.shared.previewZoom = numbers[1]
                case "wait":
                    try? await Task.sleep(for: .seconds(numbers.first ?? 1))
                case "type":
                    let text = String(argument).replacingOccurrences(of: "\\n", with: "\n")
                    for ch in text {
                        tv.insertText(String(ch), replacementRange: tv.selectedRange())
                        try? await Task.sleep(for: .seconds(ch == "\n" ? charDelay * 4 : charDelay))
                    }
                case "paste":
                    let text = String(argument).replacingOccurrences(of: "\\n", with: "\n")
                    tv.insertText(text, replacementRange: tv.selectedRange())
                case "select":
                    let r = (tv.string as NSString).range(of: String(argument), options: .backwards)
                    if r.location != NSNotFound { tv.setSelectedRange(r) }
                case "caret":
                    tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
                case "format":
                    let item = NSMenuItem()
                    item.tag = Int(numbers.first ?? 0)
                    controller.applyFormat(item)
                case "mode":
                    let item = NSMenuItem()
                    item.tag = Int(numbers.first ?? 1)
                    controller.setViewMode(item)
                case "scroll":
                    controller.editor.scroll(toLine: numbers.first ?? 1)
                    controller.content.preview.scroll(toLine: numbers.first ?? 1)
                default:
                    DiagnosticSnapshot.log("Demo: unbekannte Zeile \(line)")
                }
            }

            recording = false
            await capture.value
            try? timestamps.joined(separator: "\n").write(
                to: dir.appendingPathComponent("times.txt"), atomically: true, encoding: .utf8)
            try? "\(frameIndex) Bilder, \(fps) fps\n".write(to: dir.appendingPathComponent("done.txt"), atomically: true, encoding: .utf8)
            Preferences.shared.editorZoom = savedZoom.0
            Preferences.shared.previewZoom = savedZoom.1
            if let savedFrame { UserDefaults.standard.set(savedFrame, forKey: frameKey) }
            else { UserDefaults.standard.removeObject(forKey: frameKey) }
            UserDefaults.standard.synchronize()
            exit(0)
        }
    }

    /// Rendert das ganze Fenster inklusive Titelleiste, Symbolleiste und Vorschau.
    private static func captureFrame(_ window: NSWindow, to dir: URL) {
        guard let frameView = window.contentView?.superview,
              let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { return }
        frameView.cacheDisplay(in: frameView.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: dir.appendingPathComponent(String(format: "frame-%04d.png", frameIndex)))
        timestamps.append(String(format: "%.3f", Date().timeIntervalSince(start)))
        frameIndex += 1
    }
}
