import Foundation

/// Wandelt Dateiinhalte robust in Text um.
///
/// Reihenfolge: Byte-Order-Mark, dann UTF-8, dann bei HTML eine deklarierte
/// Zeichensatzangabe, zuletzt Windows-1252 (deckt Latin-1 ab und scheitert nie).
public enum TextDecoding {
    public static func decode(_ data: Data) -> String {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            return String(decoding: data.dropFirst(3), as: UTF8.self)
        }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            if let s = String(data: data, encoding: .utf16) { return s }
        }
        if let s = String(data: data, encoding: .utf8) {
            return s
        }
        if let declared = declaredHTMLCharset(in: data),
           let s = String(data: data, encoding: declared) {
            return s
        }
        if let s = String(data: data, encoding: .windowsCP1252) {
            return s
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Sucht in den ersten Kilobytes nach `<meta charset=…>` bzw. `content="…; charset=…"`.
    static func declaredHTMLCharset(in data: Data) -> String.Encoding? {
        let head = String(decoding: data.prefix(4096), as: UTF8.self).lowercased()
        guard let range = head.range(of: "charset=") else { return nil }
        let rest = head[range.upperBound...].drop(while: { $0 == "\"" || $0 == "'" || $0 == " " })
        let name = rest.prefix(while: { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
        guard !name.isEmpty else { return nil }
        let cf = CFStringConvertIANACharSetNameToEncoding(String(name) as CFString)
        guard cf != kCFStringEncodingInvalidId else { return nil }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
    }
}
