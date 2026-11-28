import AppKit

/// Plain text, code, JSON, RTF and rendered Markdown.
///
/// Plain text uses TextKit 2, which lays out only the visible part of the document, so large files
/// open and scroll fast. Rich text uses TextKit 1 because TextKit 2 does not draw NSTextTable,
/// which Markdown and RTF tables need; those documents are small enough that full layout is cheap.
@MainActor
final class TextViewController: NSViewController, ZoomActions {
    enum Text {
        /// Editable plain text. Edits register with the window's undo manager, which is the
        /// document's, so they mark the document as edited.
        case plain(String)
        case rich(NSAttributedString)
    }

    private let text: Text
    private(set) var textView: NSTextView!
    private var scrollView: NSScrollView!

    init(text: Text) {
        self.text = text
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func loadView() {
        switch text {
        case .plain: scrollView = NSTextView.scrollableTextView()
        case .rich: scrollView = Self.textKit1ScrollView()
        }
        scrollView.allowsMagnification = true
        scrollView.minMagnification = 0.5
        scrollView.maxMagnification = 4
        textView = scrollView.documentView as? NSTextView

        textView.isSelectable = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticLinkDetectionEnabled = false
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor

        switch text {
        case .plain(let string):
            textView.isEditable = true
            textView.allowsUndo = true
            textView.isRichText = false
            textView.importsGraphics = false
            // Code, JSON and Markdown source must keep the exact characters typed.
            textView.isAutomaticQuoteSubstitutionEnabled = false
            textView.isAutomaticDashSubstitutionEnabled = false
            textView.isAutomaticTextReplacementEnabled = false
            textView.isAutomaticSpellingCorrectionEnabled = false
            textView.isContinuousSpellCheckingEnabled = false
            textView.smartInsertDeleteEnabled = false
            textView.textContainerInset = NSSize(width: 12, height: 12)
            textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            textView.textColor = .textColor
            textView.string = string
        case .rich(let attributed):
            textView.isEditable = false
            textView.allowsUndo = false
            textView.isRichText = true
            // RTF usually hard-codes black text; map it like TextEdit does so it stays readable in
            // Dark Mode.
            textView.usesAdaptiveColorMappingForDarkAppearance = true
            textView.textContainerInset = NSSize(width: 32, height: 28)
            textView.textStorage?.setAttributedString(attributed)
        }
        view = scrollView
    }

    private static func textKit1ScrollView() -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .noBorder
        let textView = NSTextView(usingTextLayoutManager: false)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        scrollView.documentView = textView
        return scrollView
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(textView)
    }

    var string: String { textView.string }

    func zoomIn(_ sender: Any?) { setMagnification(scrollView.magnification * 1.2) }
    func zoomOut(_ sender: Any?) { setMagnification(scrollView.magnification / 1.2) }
    func zoomActualSize(_ sender: Any?) { setMagnification(1) }
    func zoomToFit(_ sender: Any?) { setMagnification(1) }

    private func setMagnification(_ value: CGFloat) {
        scrollView.magnification = min(max(value, scrollView.minMagnification), scrollView.maxMagnification)
    }
}

/// A viewer whose text the document writes back on save.
@MainActor
protocol EditableTextProviding {
    var currentText: String { get }
}

extension TextViewController: EditableTextProviding {
    var currentText: String { string }
}
