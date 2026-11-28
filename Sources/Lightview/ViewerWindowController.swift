import AppKit
import LightviewCore

@MainActor
final class ViewerWindowController: NSWindowController {
    /// The window's starting shape, sized to the content so it opens without empty bands.
    private enum Layout {
        /// A PDF page shown whole: the width follows the page's proportions.
        case page(aspectRatio: CGFloat, sidebarWidth: CGFloat)
        /// Quick Look scales slides to the window width, so the height follows the slide size.
        case slide(aspectRatio: CGFloat)
        /// Quick Look draws Word pages at a fixed width of about 620 pt, centered.
        case wordPage
        case sheet
        /// Markdown and plain text wrap to the window, so a reading width needs no empty margin.
        case text

        private static let pageMargin: CGFloat = 16
        private static let wordPageWidth: CGFloat = 640

        init?(content: LoadedContent) {
            switch content {
            case .pdf(let document):
                guard let page = document.page(at: 0) else { return nil }
                var bounds = page.bounds(for: .cropBox).size
                if page.rotation % 180 != 0 { bounds = NSSize(width: bounds.height, height: bounds.width) }
                guard bounds.width > 0, bounds.height > 0 else { return nil }
                let sidebar: CGFloat = PDFViewController.opensWithSidebar(pageCount: document.pageCount) ? 141 : 0
                self = .page(aspectRatio: bounds.width / bounds.height, sidebarWidth: sidebar)
            case .spreadsheet:
                self = .sheet
            case .markdown, .plainText, .richText:
                self = .text
            case .quickLook(let url):
                switch url.pathExtension.lowercased() {
                case "pptx", "ppsx", "potx", "pptm":
                    self = .slide(aspectRatio: SlideSize.aspectRatio(of: url).map { CGFloat($0) } ?? 16 / 9)
                case "ppt", "pps", "key", "odp":
                    self = .slide(aspectRatio: 16 / 9)
                case "xls", "numbers", "ods":
                    self = .sheet
                case "docx", "doc", "dotx", "dot", "docm", "pages", "odt", "rtfd":
                    self = .wordPage
                default:
                    return nil
                }
            default:
                return nil
            }
        }

        var isLandscape: Bool {
            switch self {
            case .page(let ratio, _), .slide(let ratio): ratio > 1
            case .wordPage, .text: false
            case .sheet: true
            }
        }

        /// Text has no shape of its own, so its tab keeps the size the reader chose.
        var reshapesOnTabSwitch: Bool {
            if case .text = self { false } else { true }
        }

        func contentSize(within visible: NSSize) -> NSSize {
            let maxWidth = visible.width * 0.9
            let maxHeight = visible.height * 0.9
            switch self {
            case .page(let ratio, let sidebar):
                let margin = Self.pageMargin
                var height = min(maxHeight, ratio > 1 ? 800 : 1000)
                var width = (height - margin) * ratio + margin + sidebar
                if width > min(maxWidth, 1180) {
                    width = min(maxWidth, 1180)
                    height = (width - sidebar - margin) / ratio + margin
                }
                return NSSize(width: width.rounded(), height: height.rounded())
            case .slide(let ratio):
                var width = min(maxWidth, 1180)
                var height = width / ratio
                if height > maxHeight {
                    height = maxHeight
                    width = height * ratio
                }
                return NSSize(width: width.rounded(), height: height.rounded())
            case .wordPage:
                return NSSize(width: min(maxWidth, Self.wordPageWidth), height: min(maxHeight, 900))
            case .sheet:
                return NSSize(width: min(maxWidth, 1180), height: min(maxHeight, 740))
            case .text:
                return NSSize(width: min(maxWidth, 760), height: min(maxHeight, 960))
            }
        }
    }

    private let viewer: NSViewController
    private let layout: Layout?

    init(content: LoadedContent) {
        let layout = Layout(content: content)
        self.layout = layout
        switch content {
        case .pdf(let document): viewer = PDFViewController(document: document)
        case .markdown(let decoded): viewer = MarkdownViewController(source: decoded.text)
        case .richText(let text): viewer = TextViewController(text: .rich(text))
        case .plainText(let decoded): viewer = TextViewController(text: .plain(decoded.text))
        case .spreadsheet(let url): viewer = SheetViewController(url: url)
        case .quickLook(let url): viewer = QuickLookViewController(url: url)
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: true
        )
        // Every document opens as a tab of the frontmost Lightview window.
        window.tabbingMode = .preferred
        window.tabbingIdentifier = "Lightview.document"
        window.minSize = NSSize(width: 360, height: 240)
        super.init(window: window)

        window.contentViewController = viewer
        if let provider = viewer as? ToolbarProviding {
            window.toolbar = provider.makeToolbar()
            window.toolbarStyle = .unified
        }
        window.setFrame(Self.frame(for: layout, of: window, on: NSScreen.main), display: false)
        shouldCascadeWindows = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    var printableView: NSView? {
        (viewer as? MarkdownViewController)?.printableView ?? (viewer as? TextViewController)?.textView
    }

    var editableText: String? {
        (viewer as? EditableTextProviding)?.currentText
    }

    func applyPreferredLayout() {
        guard let window, let layout, layout.reshapesOnTabSwitch,
              !window.styleMask.contains(.fullScreen), !window.isZoomed else { return }
        let size = window.contentLayoutRect.size
        guard layout.isLandscape != (size.width > size.height) else { return }
        window.setFrame(Self.frame(for: layout, of: window, on: window.screen, anchoredTo: window.frame), display: true)
    }

    private static func frame(for layout: Layout?, of window: NSWindow, on screen: NSScreen?, anchoredTo anchor: NSRect? = nil) -> NSRect {
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let chrome = window.frame.height - window.contentLayoutRect.height
        let available = NSSize(width: visible.width, height: visible.height - chrome)
        let content = layout?.contentSize(within: available)
            ?? NSSize(width: min(900, available.width * 0.9), height: min(960, available.height * 0.9))
        let size = NSSize(width: content.width, height: content.height + chrome)
        let x = (anchor?.midX ?? visible.midX) - size.width / 2
        let y = anchor.map { $0.maxY - size.height } ?? visible.midY - size.height / 2
        return NSRect(
            x: min(max(x, visible.minX), visible.maxX - size.width),
            y: min(max(y, visible.minY), visible.maxY - size.height),
            width: size.width,
            height: size.height
        )
    }
}

@MainActor
protocol ToolbarProviding {
    func makeToolbar() -> NSToolbar
}
