import AppKit

/// Der Texteditor. In Etappe 1 ein schlichtes `NSTextView` für reinen Text.
final class EditorViewController: NSViewController {
    let scrollView = NSTextView.scrollableTextView()
    var textView: NSTextView { scrollView.documentView as! NSTextView }

    private var pendingText: String?

    override func loadView() {
        configureTextView()
        scrollView.frame = NSRect(x: 0, y: 0, width: 1100, height: 760)
        view = scrollView
        if let pendingText {
            textView.string = pendingText
            self.pendingText = nil
        }
    }

    var text: String {
        isViewLoaded ? textView.string : (pendingText ?? "")
    }

    func setText(_ text: String) {
        if isViewLoaded {
            textView.string = text
            textView.undoManager?.removeAllActions(withTarget: textView.textStorage as Any)
        } else {
            pendingText = text
        }
    }

    private func configureTextView() {
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true

        let tv = textView
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.smartInsertDeleteEnabled = false
        tv.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        tv.textContainerInset = NSSize(width: 24, height: 20)
        tv.isHorizontallyResizable = false
        tv.textContainer?.widthTracksTextView = true
    }
}
