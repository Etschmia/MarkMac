import Foundation

/// Text samt Kodierung der Datei, damit sie beim Sichern erhalten bleibt.
public struct DecodedText: Equatable, Sendable {
    public var text: String
    public var encoding: String.Encoding
    /// Byte-Order-Mark am Dateianfang (leer, wenn keine vorhanden war).
    public var byteOrderMark: [UInt8]

    public init(text: String, encoding: String.Encoding = .utf8, byteOrderMark: [UInt8] = []) {
        self.text = text
        self.encoding = encoding
        self.byteOrderMark = byteOrderMark
    }
}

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

    /// Wie `decode`, aber verlustfrei umkehrbar: `encode` erzeugt aus dem Ergebnis wieder dieselben Bytes.
    public static func decodePreservingEncoding(_ data: Data) -> DecodedText {
        let marks: [(bytes: [UInt8], encoding: String.Encoding)] = [
            ([0xEF, 0xBB, 0xBF], .utf8), ([0xFF, 0xFE], .utf16LittleEndian), ([0xFE, 0xFF], .utf16BigEndian),
        ]
        for mark in marks where data.starts(with: mark.bytes) {
            if let text = String(data: data.dropFirst(mark.bytes.count), encoding: mark.encoding) {
                return DecodedText(text: text, encoding: mark.encoding, byteOrderMark: mark.bytes)
            }
        }
        for encoding in [String.Encoding.utf8, .windowsCP1252] {
            if let text = String(data: data, encoding: encoding), text.data(using: encoding) == data {
                return DecodedText(text: text, encoding: encoding)
            }
        }
        // Latin-1 ordnet jedem Byte ein Zeichen zu und geht damit immer.
        return DecodedText(text: String(data: data, encoding: .isoLatin1) ?? "", encoding: .isoLatin1)
    }

    /// Text in der ursprünglichen Kodierung, `nil`, wenn sie ein Zeichen nicht darstellen kann.
    public static func encode(_ text: String, like original: DecodedText) -> Data? {
        text.data(using: original.encoding).map { Data(original.byteOrderMark) + $0 }
    }

    /// Nullbytes kommen in Textdateien nicht vor (außer in UTF-16, das an der BOM erkannt wird).
    public static func looksBinary(_ data: Data) -> Bool {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { return false }
        return data.prefix(8192).contains(0)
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
