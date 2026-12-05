import Foundation

/// Zuordnung zwischen UTF-16-Offsets (wie NSString/NSTextView sie verwenden) und Zeilennummern.
/// Zeilen zählen ab 1, passend zu cmarks `data-sourcepos`.
public struct LineIndex: Sendable {
    /// UTF-16-Offset des ersten Zeichens jeder Zeile.
    public private(set) var lineStarts: [Int]
    public let length: Int

    public init(_ text: String) {
        var starts = [0]
        var offset = 0
        for unit in text.utf16 {
            offset += 1
            if unit == 0x0A { starts.append(offset) }
        }
        lineStarts = starts
        length = offset
    }

    public var lineCount: Int { lineStarts.count }

    /// Zeile (ab 1) des Zeichens an `offset`.
    public func line(at offset: Int) -> Int {
        let target = max(0, min(offset, length))
        var low = 0
        var high = lineStarts.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if lineStarts[mid] <= target { low = mid } else { high = mid - 1 }
        }
        return low + 1
    }

    /// UTF-16-Offset des Zeilenanfangs von `line` (ab 1, wird begrenzt).
    public func offset(ofLine line: Int) -> Int {
        let index = max(1, min(line, lineStarts.count)) - 1
        return lineStarts[index]
    }
}
