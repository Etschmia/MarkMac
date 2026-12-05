import Foundation

/// Formate, die Mark nicht direkt bearbeitet, sondern beim Öffnen nach Markdown
/// konvertiert und als neues, ungespeichertes Dokument anzeigt.
public enum ImportFormat: String, CaseIterable, Sendable {
    case html
    case textile

    public static let htmlExtensions: Set<String> = ["html", "htm", "xhtml"]
    public static let textileExtensions: Set<String> = ["textile"]

    /// Ermittelt das Importformat anhand der Dateiendung, `nil` für Markdown und alles andere.
    public init?(fileExtension ext: String) {
        let e = ext.lowercased()
        if Self.htmlExtensions.contains(e) { self = .html }
        else if Self.textileExtensions.contains(e) { self = .textile }
        else { return nil }
    }

    /// Name für das neue Dokument: Dateiname ohne Endung.
    public static func draftName(for url: URL) -> String {
        url.deletingPathExtension().lastPathComponent
    }
}
