import Foundation

/// Einstiegspunkt für die Konvertierung importierter Dateien nach Markdown.
public enum Importer {
    public static func markdown(from data: Data, format: ImportFormat) -> String {
        let source = TextDecoding.decode(data)
        switch format {
        case .html:
            return HTMLToMarkdown.convert(source)
        case .textile:
            return TextileToMarkdown.convert(source)
        }
    }
}
