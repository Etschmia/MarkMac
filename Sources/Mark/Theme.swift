import AppKit
import MarkCore

/// Farben und Schriften der App, abgeleitet aus der gemeinsamen `Palette`.
enum Theme {
    static let palette = Palette.standard

    private static var cache: [Palette.Role: NSColor] = [:]

    /// Dynamische Farbe, die automatisch zwischen Hell und Dunkel wechselt.
    static func color(_ role: Palette.Role) -> NSColor {
        if let c = cache[role] { return c }
        let c = NSColor(name: NSColor.Name("mark.\(role.rawValue)")) { appearance in
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return nsColor(palette.hex(role, dark: dark))
        }
        cache[role] = c
        return c
    }

    static func nsColor(_ hex: String) -> NSColor {
        let c = Palette.components(hex)
        return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: c.a)
    }

    static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    // MARK: Editor-Schriften

    static let baseEditorFontSize: CGFloat = 14

    struct EditorFonts {
        let regular: NSFont
        let bold: NSFont
        let italic: NSFont
        let boldItalic: NSFont

        init(size: CGFloat) {
            regular = .monospacedSystemFont(ofSize: size, weight: .regular)
            bold = .monospacedSystemFont(ofSize: size, weight: .semibold)
            let manager = NSFontManager.shared
            italic = manager.convert(regular, toHaveTrait: .italicFontMask)
            boldItalic = manager.convert(bold, toHaveTrait: .italicFontMask)
        }
    }
}
