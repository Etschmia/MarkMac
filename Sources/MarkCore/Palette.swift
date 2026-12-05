import Foundation

/// Die gemeinsame Farbwelt von Editor, Vorschau und HTML-Export:
/// warmes Papierweiß bzw. Anthrazit, Brauntöne, zurückhaltende Terrakotta als Akzent.
/// Einzige Quelle der Wahrheit – die Vorschau bekommt daraus CSS-Variablen.
public struct Palette: Sendable {
    public enum Role: String, CaseIterable, Sendable {
        case background, surface, border
        case text, textStrong, muted
        case accent, accentSoft, link, code, selection
        case synKeyword, synString, synNumber, synComment, synFunction, synType, synAttribute
    }

    public let light: [Role: String]
    public let dark: [Role: String]

    public func hex(_ role: Role, dark isDark: Bool) -> String {
        (isDark ? dark : light)[role] ?? "#FF00FF"
    }

    public static let standard = Palette(
        light: [
            .background: "#FAF9F5",
            .surface: "#F1EEE6",
            .border: "#E3DED2",
            .text: "#3A342D",
            .textStrong: "#211D19",
            .muted: "#8E8474",
            .accent: "#C2613D",
            .accentSoft: "#C2613D1F",
            .link: "#A9532F",
            .code: "#8A4B2C",
            .selection: "#E7CDBE",
            .synKeyword: "#A8502E",
            .synString: "#5D7633",
            .synNumber: "#94651C",
            .synComment: "#9A907F",
            .synFunction: "#6E5794",
            .synType: "#2F6E72",
            .synAttribute: "#7D5D2C",
        ],
        dark: [
            .background: "#262624",
            .surface: "#30302D",
            .border: "#403D38",
            .text: "#DCD6CA",
            .textStrong: "#F3EFE6",
            .muted: "#9A9385",
            .accent: "#D97757",
            .accentSoft: "#D977572E",
            .link: "#E38C6B",
            .code: "#E2B38D",
            .selection: "#5A4236",
            .synKeyword: "#E08A66",
            .synString: "#A9BC7A",
            .synNumber: "#D9AE6A",
            .synComment: "#8C857A",
            .synFunction: "#B9A6DA",
            .synType: "#86BBBA",
            .synAttribute: "#D4B07E",
        ]
    )

    /// CSS-Variablen `--mark-<rolle>`. Ohne Klasse folgt die Seite `prefers-color-scheme`,
    /// mit `class="light"`/`"dark"` am `<html>` ist der Modus erzwungen.
    public func css() -> String {
        func block(_ isDark: Bool) -> String {
            Role.allCases.map { "  --mark-\(cssName($0)): \(hex($0, dark: isDark));" }.joined(separator: "\n")
        }
        return """
        :root, :root.light {
        \(block(false))
          color-scheme: light;
        }
        :root.dark {
        \(block(true))
          color-scheme: dark;
        }
        @media (prefers-color-scheme: dark) {
          :root:not(.light) {
        \(block(true))
            color-scheme: dark;
          }
        }
        """
    }

    private func cssName(_ role: Role) -> String {
        // camelCase → kebab-case
        role.rawValue.reduce(into: "") { result, ch in
            if ch.isUppercase { result += "-" + ch.lowercased() } else { result.append(ch) }
        }
    }

    /// Zerlegt `#RRGGBB` oder `#RRGGBBAA` in Komponenten 0…1.
    public static func components(_ hex: String) -> (r: Double, g: Double, b: Double, a: Double) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6 || s.count == 8, let value = UInt64(s, radix: 16) else { return (1, 0, 1, 1) }
        let hasAlpha = s.count == 8
        let v = hasAlpha ? value : (value << 8 | 0xFF)
        return (
            Double((v >> 24) & 0xFF) / 255,
            Double((v >> 16) & 0xFF) / 255,
            Double((v >> 8) & 0xFF) / 255,
            Double(v & 0xFF) / 255
        )
    }
}
