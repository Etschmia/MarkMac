import AppKit
import MarkCore

/// Wendet die Tokens aus `MarkdownSyntax` bzw. `CodeSyntax` dezent auf den Textspeicher an.
/// Nach einer Bearbeitung wird bei Markdown nur der betroffene Absatz neu eingefärbt, außer die
/// Struktur der Codeblöcke hat sich geändert – dann das ganze Dokument. Bei Quelltext reicht
/// der Bereich so weit, wie sich Tokens geändert haben.
final class EditorHighlighter: NSObject, NSTextStorageDelegate {
    var fonts = Theme.EditorFonts(size: Theme.baseEditorFontSize) {
        didSet { paragraphStyle = Self.makeParagraphStyle(for: fonts.regular) }
    }
    private(set) lazy var paragraphStyle = Self.makeParagraphStyle(for: fonts.regular)
    /// Was der Editor zeigt. Nach einer Änderung muss `highlightAll` folgen.
    var kind: DocumentKind = .markdown
    private var fenceLineCount = 0
    private var codeTokens: [CodeSyntax.Token] = []
    /// Größere Quelltexte bleiben ungefärbt, damit das Tippen flüssig bleibt.
    private static let maxCodeLength = 1_500_000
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
        let full = NSRange(location: 0, length: storage.length)
        codeTokens = []
        switch kind {
        case .markdown:
            fenceLineCount = MarkdownSyntax.fenceLineCount(in: storage.string as NSString)
            apply(storage, range: full)
        case .plain:
            reset(storage, range: full)
        case .code(let language):
            if storage.length <= Self.maxCodeLength {
                codeTokens = CodeSyntax.tokens(in: storage.string as NSString, language: language)
            }
            applyCode(storage, range: full)
        }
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
        switch kind {
        case .markdown:
            break
        case .plain:
            return reset(textStorage, range: text.lineRange(for: editedRange))
        case .code(let language):
            let old = codeTokens
            codeTokens = textStorage.length <= Self.maxCodeLength ? CodeSyntax.tokens(in: text, language: language) : []
            let changed = CodeSyntax.changedRange(old: old, new: codeTokens, edited: editedRange, delta: delta)
            let target = NSUnionRange(changed, text.lineRange(for: editedRange))
            return applyCode(textStorage, range: NSIntersectionRange(target, NSRange(location: 0, length: text.length)))
        }
        let fences = MarkdownSyntax.fenceLineCount(in: text)
        if fences != fenceLineCount {
            fenceLineCount = fences
            apply(textStorage, range: NSRange(location: 0, length: textStorage.length))
        } else {
            apply(textStorage, range: text.lineRange(for: editedRange))
        }
    }

    /// Nur Grundschrift und -farbe, ohne Hervorhebung.
    private func reset(_ storage: NSTextStorage, range: NSRange) {
        isApplying = true
        defer { isApplying = false }
        storage.setAttributes(baseAttributes, range: range)
    }

    private func applyCode(_ storage: NSTextStorage, range: NSRange) {
        isApplying = true
        defer { isApplying = false }
        storage.beginEditing()
        storage.setAttributes(baseAttributes, range: range)
        for token in codeTokens {
            if token.range.location >= NSMaxRange(range) { break }
            let r = NSIntersectionRange(token.range, range)
            guard r.length > 0 else { continue }
            storage.addAttribute(.foregroundColor, value: Theme.color(Self.role(for: token.kind)), range: r)
        }
        storage.endEditing()
    }

    /// Farben für Quelltext: die des Markdown-Editors, dazu nur Grün für Zeichenketten und
    /// Ocker für Zahlen und Konstanten.
    private static func role(for kind: CodeSyntax.Kind) -> Palette.Role {
        switch kind {
        case .comment: .muted
        case .keyword, .deleted: .link
        case .variable: .code
        case .type, .key: .synAttribute
        case .string, .inserted: .synString
        case .number, .constant: .synNumber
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
