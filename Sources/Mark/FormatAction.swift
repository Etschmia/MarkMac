import AppKit
import MarkCore

/// Alle Formatierungsbefehle von Symbolleiste und Format-Menü.
/// Der Rohwert dient als `tag` der Menüeinträge.
enum FormatAction: Int, CaseIterable {
    case bold = 1, italic, strikethrough, inlineCode
    case link, image
    case quote, codeBlock
    case bulletList, numberedList, checklist
    case table, horizontalRule
    case paragraph = 100
    case heading1 = 101, heading2, heading3, heading4, heading5, heading6

    var title: String {
        switch self {
        case .bold: "Fett"
        case .italic: "Kursiv"
        case .strikethrough: "Durchgestrichen"
        case .inlineCode: "Inline-Code"
        case .link: "Link"
        case .image: "Bild"
        case .quote: "Zitat"
        case .codeBlock: "Codeblock"
        case .bulletList: "Aufzählung"
        case .numberedList: "Nummerierte Liste"
        case .checklist: "Checkliste"
        case .table: "Tabelle"
        case .horizontalRule: "Trennlinie"
        case .paragraph: "Text"
        default: "Überschrift \(headingLevel)"
        }
    }

    var menuTitle: String {
        switch self {
        case .link: "Link einfügen …"
        case .image: "Bild einfügen …"
        case .table: "Tabelle einfügen"
        case .horizontalRule: "Trennlinie einfügen"
        default: title
        }
    }

    var symbol: String {
        switch self {
        case .bold: "bold"
        case .italic: "italic"
        case .strikethrough: "strikethrough"
        case .inlineCode: "chevron.left.forwardslash.chevron.right"
        case .link: "link"
        case .image: "photo"
        case .quote: "text.quote"
        case .codeBlock: "curlybraces.square"
        case .bulletList: "list.bullet"
        case .numberedList: "list.number"
        case .checklist: "checklist"
        case .table: "tablecells"
        case .horizontalRule: "minus"
        case .paragraph: "textformat"
        default: "textformat.size"
        }
    }

    /// Tastenkürzel (Taste, Modifikatoren). Orientiert an Mac-Konventionen
    /// (⌘B/⌘I/⌘K, Listen wie in Notizen), ohne Standardbelegungen zu überschreiben.
    var shortcut: (String, NSEvent.ModifierFlags)? {
        switch self {
        case .bold: ("b", [.command])
        case .italic: ("i", [.command])
        case .strikethrough: ("x", [.command, .shift])
        case .inlineCode: ("c", [.command, .option])
        case .codeBlock: ("c", [.command, .option, .shift])
        case .link: ("k", [.command])
        case .image: ("k", [.command, .shift])
        case .quote: ("'", [.command])
        case .bulletList: ("7", [.command, .shift])
        case .numberedList: ("9", [.command, .shift])
        case .checklist: ("l", [.command, .shift])
        case .paragraph: ("0", [.command, .option])
        case .heading1, .heading2, .heading3, .heading4, .heading5, .heading6:
            ("\(headingLevel)", [.command, .option])
        case .table, .horizontalRule: nil
        }
    }

    var shortcutDescription: String {
        guard let (key, mods) = shortcut else { return "" }
        var s = ""
        if mods.contains(.control) { s += "⌃" }
        if mods.contains(.option) { s += "⌥" }
        if mods.contains(.shift) { s += "⇧" }
        if mods.contains(.command) { s += "⌘" }
        return s + key.uppercased()
    }

    var headingLevel: Int { rawValue >= 100 ? rawValue - 100 : 0 }

    static let headings: [FormatAction] = [.paragraph, .heading1, .heading2, .heading3, .heading4, .heading5, .heading6]

    func edit(in text: NSString, selection: NSRange, clipboardURL: String?) -> TextEdit {
        switch self {
        case .bold: MarkdownFormatter.toggleInline(.bold, in: text, selection: selection)
        case .italic: MarkdownFormatter.toggleInline(.italic, in: text, selection: selection)
        case .strikethrough: MarkdownFormatter.toggleInline(.strikethrough, in: text, selection: selection)
        case .inlineCode: MarkdownFormatter.toggleInline(.code, in: text, selection: selection)
        case .link: MarkdownFormatter.link(in: text, selection: selection, url: clipboardURL)
        case .image: MarkdownFormatter.link(in: text, selection: selection, url: clipboardURL, image: true)
        case .quote: MarkdownFormatter.toggleLineStyle(.quote, in: text, selection: selection)
        case .codeBlock: MarkdownFormatter.codeBlock(in: text, selection: selection)
        case .bulletList: MarkdownFormatter.toggleLineStyle(.bullet, in: text, selection: selection)
        case .numberedList: MarkdownFormatter.toggleLineStyle(.numbered, in: text, selection: selection)
        case .checklist: MarkdownFormatter.toggleLineStyle(.task, in: text, selection: selection)
        case .table: MarkdownFormatter.table(in: text, selection: selection)
        case .horizontalRule: MarkdownFormatter.horizontalRule(in: text, selection: selection)
        default: MarkdownFormatter.setHeading(headingLevel, in: text, selection: selection)
        }
    }

    /// Menüeintrag, der über die Responder-Kette `applyFormat(_:)` aufruft.
    func menuItem() -> NSMenuItem {
        let item = NSMenuItem(title: menuTitle, action: #selector(MarkTextView.applyFormat(_:)), keyEquivalent: shortcut?.0 ?? "")
        if let (_, mods) = shortcut { item.keyEquivalentModifierMask = mods }
        item.tag = rawValue
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        return item
    }
}

extension MarkTextView {
    /// Führt einen Formatierungsbefehl aus (Menü, Symbolleiste, Tastenkürzel). Rückgängig machbar.
    @objc func applyFormat(_ sender: Any?) {
        let tag = (sender as? NSMenuItem)?.tag ?? (sender as? NSToolbarItem)?.tag ?? 0
        guard let action = FormatAction(rawValue: tag) else { return }
        perform(action)
    }

    func perform(_ action: FormatAction) {
        guard isEditable, allowsMarkdownFormatting, let storage = textStorage else { return }
        let edit = action.edit(in: string as NSString, selection: selectedRange(), clipboardURL: Self.clipboardURL())
        breakUndoCoalescing()
        guard shouldChangeText(in: edit.range, replacementString: edit.replacement) else { return }
        storage.replaceCharacters(in: edit.range, with: edit.replacement)
        didChangeText()
        undoManager?.setActionName(action.title)
        breakUndoCoalescing()
        setSelectedRange(edit.selection)
        scrollRangeToVisible(edit.selection)
    }

    private static func clipboardURL() -> String? {
        guard let s = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              MarkdownFormatter.looksLikeURL(s) else { return nil }
        return s
    }
}
