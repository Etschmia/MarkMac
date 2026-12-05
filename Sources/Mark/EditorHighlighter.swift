import AppKit
import MarkCore

/// Wendet die Tokens aus `MarkdownSyntax` dezent auf den Textspeicher an.
/// Nach einer Bearbeitung wird nur der betroffene Absatz neu eingefärbt, außer die
/// Struktur der Codeblöcke hat sich geändert – dann das ganze Dokument.
final class EditorHighlighter: NSObject, NSTextStorageDelegate {
    var fonts = Theme.EditorFonts(size: Theme.baseEditorFontSize) {
        didSet { paragraphStyle = Self.makeParagraphStyle(for: fonts.regular) }
    }
    private(set) lazy var paragraphStyle = Self.makeParagraphStyle(for: fonts.regular)
    private var fenceLineCount = 0
    private var isApplying = false

    static func makeParagraphStyle(for font: NSFont) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineHeightMultiple = 1.18
        style.paragraphSpacing = font.pointSize * 0.1
        return style
    }

    var baseAttributes: [NSAttributedString.Key: Any] {
        [
            .font: fonts.regular,
            .foregroundColor: Theme.color(.text),
            .paragraphStyle: paragraphStyle,
        ]
    }

    /// Alles neu einfärben (Laden, Zoom, Erscheinungsbild).
    func highlightAll(_ storage: NSTextStorage) {
        fenceLineCount = MarkdownSyntax.fenceLineCount(in: storage.string as NSString)
        apply(storage, range: NSRange(location: 0, length: storage.length))
    }

    /// Nach einem Zoom: nur die Schriften austauschen, ohne neu zu analysieren.
    func rescale(_ storage: NSTextStorage, from old: Theme.EditorFonts) {
        isApplying = true
        defer { isApplying = false }
        let full = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.enumerateAttribute(.font, in: full) { value, range, _ in
            let font = value as? NSFont
            let replacement: NSFont
            switch font {
            case old.bold?: replacement = fonts.bold
            case old.italic?: replacement = fonts.italic
            case old.boldItalic?: replacement = fonts.boldItalic
            default: replacement = fonts.regular
            }
            storage.addAttribute(.font, value: replacement, range: range)
        }
        storage.addAttribute(.paragraphStyle, value: paragraphStyle, range: full)
        storage.endEditing()
    }

    func textStorage(
        _ textStorage: NSTextStorage,
        didProcessEditing editedMask: NSTextStorageEditActions,
        range editedRange: NSRange,
        changeInLength delta: Int
    ) {
        guard editedMask.contains(.editedCharacters), !isApplying else { return }
        let text = textStorage.string as NSString
        let fences = MarkdownSyntax.fenceLineCount(in: text)
        if fences != fenceLineCount {
            fenceLineCount = fences
            apply(textStorage, range: NSRange(location: 0, length: textStorage.length))
        } else {
            apply(textStorage, range: text.lineRange(for: editedRange))
        }
    }

    private func apply(_ storage: NSTextStorage, range: NSRange) {
        let text = storage.string as NSString
        let lines = text.lineRange(for: NSRange(location: min(range.location, text.length), length: 0)).location
        let end = NSMaxRange(text.lineRange(for: NSRange(location: min(NSMaxRange(range), text.length), length: 0)))
        let target = NSRange(location: lines, length: max(0, end - lines))
        guard target.length > 0 || storage.length == 0 else { return }

        isApplying = true
        defer { isApplying = false }

        storage.beginEditing()
        storage.setAttributes(baseAttributes, range: target)
        for token in MarkdownSyntax.tokens(in: text, range: target) {
            let r = NSIntersectionRange(token.range, target)
            guard r.length > 0 else { continue }
            style(token.kind, storage, r)
        }
        storage.endEditing()
    }

    private func style(_ kind: MarkdownSyntax.Kind, _ s: NSTextStorage, _ r: NSRange) {
        switch kind {
        case .heading:
            s.addAttributes([.font: fonts.bold, .foregroundColor: Theme.color(.textStrong)], range: r)
        case .marker, .listMarker, .taskBox, .tableDelimiter, .horizontalRule:
            s.addAttribute(.foregroundColor, value: Theme.color(.muted), range: r)
        case .codeFence:
            s.addAttribute(.foregroundColor, value: Theme.color(.muted), range: r)
        case .emphasis:
            let font = (s.attribute(.font, at: r.location, effectiveRange: nil) as? NSFont) == fonts.bold ? fonts.boldItalic : fonts.italic
            s.addAttribute(.font, value: font, range: r)
        case .strong:
            let font = (s.attribute(.font, at: r.location, effectiveRange: nil) as? NSFont) == fonts.italic ? fonts.boldItalic : fonts.bold
            s.addAttributes([.font: font, .foregroundColor: Theme.color(.textStrong)], range: r)
        case .strikethrough:
            s.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: Theme.color(.muted)], range: r)
        case .codeSpan, .codeBlock:
            s.addAttribute(.foregroundColor, value: Theme.color(.code), range: r)
        case .blockquote:
            s.addAttributes([.foregroundColor: Theme.color(.muted), .font: fonts.italic], range: r)
        case .linkText, .footnote:
            s.addAttribute(.foregroundColor, value: Theme.color(.link), range: r)
        case .linkURL:
            s.addAttribute(.foregroundColor, value: Theme.color(.muted), range: r)
        case .html:
            s.addAttribute(.foregroundColor, value: Theme.color(.synAttribute), range: r)
        }
    }
}
