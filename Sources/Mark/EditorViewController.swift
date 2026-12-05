import AppKit
import MarkCore

/// Der Markdown-Editor: `NSTextView` (TextKit 1) mit dezenter Syntaxhervorhebung.
final class EditorViewController: NSViewController, NSTextViewDelegate {
    let scrollView = NSScrollView()
    private(set) var textView: MarkTextView!
    let highlighter = EditorHighlighter()

    /// Wird bei jeder Textänderung aufgerufen.
    var onTextChange: (() -> Void)?
    /// Wird beim Scrollen durch den Nutzer aufgerufen (Zeile oben, gebrochen).
    var onScroll: ((Double) -> Void)?

    private var pendingText: String?
    private var lineIndex: LineIndex?
    private var programmaticScrollUntil: Date = .distantPast

    // MARK: Lebenszyklus

    override func loadView() {
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        layoutManager.allowsNonContiguousLayout = true
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)

        let tv = MarkTextView(frame: NSRect(x: 0, y: 0, width: 1100, height: 760), textContainer: container)
        textView = tv
        storage.delegate = highlighter

        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.smartInsertDeleteEnabled = false
        tv.textContainerInset = NSSize(width: 28, height: 22)
        tv.drawsBackground = true
        tv.backgroundColor = Theme.color(.background)
        tv.insertionPointColor = Theme.color(.accent)
        tv.selectedTextAttributes = [.backgroundColor: Theme.color(.selection)]
        tv.linkTextAttributes = [:]
        tv.delegate = self
        tv.typingAttributes = highlighter.baseAttributes
        tv.font = highlighter.fonts.regular

        scrollView.frame = NSRect(x: 0, y: 0, width: 1100, height: 760)
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = Theme.color(.background)
        scrollView.documentView = tv
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(clipViewDidScroll(_:)),
            name: NSView.boundsDidChangeNotification, object: scrollView.contentView
        )

        view = scrollView

        if let pendingText {
            replaceAllText(pendingText)
            self.pendingText = nil
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: Text

    var text: String {
        isViewLoaded ? textView.string : (pendingText ?? "")
    }

    func setText(_ text: String) {
        if isViewLoaded {
            replaceAllText(text)
        } else {
            pendingText = text
        }
    }

    private func replaceAllText(_ text: String) {
        let storage = textView.textStorage!
        storage.beginEditing()
        storage.setAttributedString(NSAttributedString(string: text, attributes: highlighter.baseAttributes))
        storage.endEditing()
        highlighter.highlightAll(storage)
        textView.undoManager?.removeAllActions(withTarget: storage)
        lineIndex = nil
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        onTextChange?()
    }

    func textDidChange(_ notification: Notification) {
        lineIndex = nil
        onTextChange?()
    }

    func rehighlight() {
        guard isViewLoaded else { return }
        textView.typingAttributes = highlighter.baseAttributes
        highlighter.highlightAll(textView.textStorage!)
    }

    private var currentLineIndex: LineIndex {
        if let lineIndex { return lineIndex }
        let index = LineIndex(textView.string)
        lineIndex = index
        return index
    }

    // MARK: Synchroner Bildlauf

    /// Markiert „Ende des Dokuments" beim Abgleich mit der Vorschau.
    static let endLine: Double = 1e9

    /// Zeile am oberen Rand – oder `endLine`, wenn ganz nach unten gescrollt ist.
    func syncLine() -> Double {
        let clip = scrollView.contentView.bounds
        let scrollable = textView.bounds.height > clip.height + 4
        if scrollable && clip.maxY >= textView.bounds.height - 2 { return Self.endLine }
        return topLine()
    }

    /// Zeile (ab 1, gebrochen) am oberen Rand des sichtbaren Bereichs.
    func topLine() -> Double {
        guard isViewLoaded, let layoutManager = textView.layoutManager, let container = textView.textContainer else { return 1 }
        let length = (textView.string as NSString).length
        guard length > 0 else { return 1 }
        // Der Bereich unter der Symbolleiste (contentInsets.top) ist verdeckt.
        let y = scrollView.contentView.bounds.minY + scrollView.contentInsets.top - textView.textContainerOrigin.y
        if y <= 1 { return 1 }
        let index = currentLineIndex
        let glyph = layoutManager.glyphIndex(for: NSPoint(x: 0, y: y), in: container)
        let char = layoutManager.characterIndexForGlyph(at: glyph)
        let line = index.line(at: char)
        let top = lineTop(line, index)
        let next = line < index.lineCount ? lineTop(line + 1, index) : textView.bounds.height - textView.textContainerOrigin.y
        let height = max(1, next - top)
        return Double(line) + Double(min(1, max(0, (y - top) / height)))
    }

    /// Scrollt so, dass die (gebrochene) Zeile oben steht. Löst kein `onScroll` aus.
    func scroll(toLine line: Double) {
        guard isViewLoaded else { return }
        let index = currentLineIndex
        let whole = max(1, min(Int(line.rounded(.down)), index.lineCount))
        let top = lineTop(whole, index)
        let next = whole < index.lineCount ? lineTop(whole + 1, index) : textView.bounds.height - textView.textContainerOrigin.y
        let inset = scrollView.contentInsets.top
        let y = top + (next - top) * CGFloat(line - Double(whole)) + textView.textContainerOrigin.y - inset
        let maxY = max(-inset, textView.bounds.height - scrollView.contentView.bounds.height)
        programmaticScrollUntil = Date().addingTimeInterval(0.15)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: min(max(-inset, y), maxY)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func lineTop(_ line: Int, _ index: LineIndex) -> CGFloat {
        guard let layoutManager = textView.layoutManager else { return 0 }
        let offset = index.offset(ofLine: line)
        let length = (textView.string as NSString).length
        if offset >= length {
            return layoutManager.extraLineFragmentRect.minY > 0
                ? layoutManager.extraLineFragmentRect.minY
                : layoutManager.usedRect(for: textView.textContainer!).maxY
        }
        let glyph = layoutManager.glyphIndexForCharacter(at: offset)
        return layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
    }

    @objc private func clipViewDidScroll(_ note: Notification) {
        guard Date() > programmaticScrollUntil else { return }
        onScroll?(syncLine())
    }
}

/// Textansicht des Editors. Eigene Klasse, damit später Formatierungsbefehle und Zoom
/// direkt im Responder-Chain landen.
final class MarkTextView: NSTextView {}
