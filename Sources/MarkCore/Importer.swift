import Foundation

/// Einstiegspunkt für die Konvertierung importierter Dateien nach Markdown.
public enum Importer {
    public static func markdown(from data: Data, format: ImportFormat) -> String {
        let source = TextDecoding.decode(data)
        switch format {
        case .html:
            // Konverter folgt in Etappe 4; bis dahin wird der Quelltext übernommen.
            return source
        case .textile:
            return source
        }
    }
}
