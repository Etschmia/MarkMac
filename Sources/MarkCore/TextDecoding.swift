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
        if data.starts(with: [0xFF, 0xFE, 0x00, 0x00]) || data.starts(with: [0x00, 0x00, 0xFE, 0xFF]) {
            if let s = String(data: data, encoding: .utf32) { return s }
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

    /// Wie `decode`, aber verlustfrei umkehrbar: `encode` erzeugt aus dem Ergebnis wieder dieselben
    /// Bytes. `nil` für Binärdaten (Nullzeichen) und beschädigtes UTF-16 oder UTF-32.
    public static func decodePreservingEncoding(_ data: Data) -> DecodedText? {
        // UTF-32LE zuerst: Die Kennung beginnt wie die von UTF-16LE.
        let marks: [(bytes: [UInt8], encoding: String.Encoding)] = [
            ([0xFF, 0xFE, 0x00, 0x00], .utf32LittleEndian), ([0x00, 0x00, 0xFE, 0xFF], .utf32BigEndian),
            ([0xEF, 0xBB, 0xBF], .utf8), ([0xFF, 0xFE], .utf16LittleEndian), ([0xFE, 0xFF], .utf16BigEndian),
        ]
        if let mark = marks.first(where: { data.starts(with: $0.bytes) }) {
            let body = data.dropFirst(mark.bytes.count)
            if let text = unicodeText(body, mark.encoding), bytes(of: text, mark.encoding) == Data(body) {
                guard !text.utf8.contains(0) else { return nil }
                return DecodedText(text: text, encoding: mark.encoding, byteOrderMark: mark.bytes)
            }
            // Nur hinter einer UTF-8-Kennung kann noch Text in einer 8-Bit-Kodierung stehen.
            guard mark.encoding == .utf8 else { return nil }
        }
        guard !data.contains(0) else { return nil }
        for encoding in [String.Encoding.utf8, .windowsCP1252] {
            if let text = String(data: data, encoding: encoding), bytes(of: text, encoding) == data {
                return DecodedText(text: text, encoding: encoding)
            }
        }
        // Latin-1 ordnet jedem Byte ein Zeichen zu und geht damit immer.
        return DecodedText(text: String(data: data, encoding: .isoLatin1) ?? "", encoding: .isoLatin1)
    }

    /// Text in der ursprünglichen Kodierung, `nil`, wenn sie ein Zeichen nicht darstellen kann.
    public static func encode(_ text: String, like original: DecodedText) -> Data? {
        bytes(of: text, original.encoding).map { Data(original.byteOrderMark) + $0 }
    }

    /// Unicode ohne Kennung. Nicht über Foundation: Das überspringt ein U+FEFF am Anfang und
    /// überzählige Bytes am Ende stillschweigend. Ungültige Folgen werden zu U+FFFD.
    private static func unicodeText(_ body: Data, _ encoding: String.Encoding) -> String? {
        func units<Unit: FixedWidthInteger>(_ type: Unit.Type, bigEndian: Bool) -> [Unit]? {
            let size = MemoryLayout<Unit>.size
            guard body.count % size == 0 else { return nil }
            return body.withUnsafeBytes { raw in
                (0..<(raw.count / size)).map {
                    let unit = raw.loadUnaligned(fromByteOffset: $0 * size, as: Unit.self)
                    return bigEndian ? Unit(bigEndian: unit) : Unit(littleEndian: unit)
                }
            }
        }
        switch encoding {
        case .utf8: return String(decoding: body, as: UTF8.self)
        case .utf16LittleEndian, .utf16BigEndian:
            return units(UInt16.self, bigEndian: encoding == .utf16BigEndian).map { String(decoding: $0, as: UTF16.self) }
        case .utf32LittleEndian, .utf32BigEndian:
            return units(UInt32.self, bigEndian: encoding == .utf32BigEndian).map { String(decoding: $0, as: UTF32.self) }
        default: return nil
        }
    }

    private static func bytes(of text: String, _ encoding: String.Encoding) -> Data? {
        func data<Unit: FixedWidthInteger>(_ units: [Unit], bigEndian: Bool) -> Data {
            units.map { bigEndian ? $0.bigEndian : $0.littleEndian }.withUnsafeBytes { Data($0) }
        }
        switch encoding {
        case .utf8: return Data(text.utf8)
        case .utf16LittleEndian, .utf16BigEndian: return data(Array(text.utf16), bigEndian: encoding == .utf16BigEndian)
        case .utf32LittleEndian, .utf32BigEndian: return data(text.unicodeScalars.map(\.value), bigEndian: encoding == .utf32BigEndian)
        default: return text.data(using: encoding)
        }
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
