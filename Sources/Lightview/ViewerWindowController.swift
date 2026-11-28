import AppKit
import LightviewCore

@MainActor
final class ViewerWindowController: NSWindowController {
    private enum Layout {
        case portrait
        case landscape

        init?(content: LoadedContent) {
            switch content {
            case .pdf(let document):
                guard let page = document.page(at: 0) else { return nil }
                let bounds = page.bounds(for: .cropBox)
                self = bounds.width > bounds.height ? .landscape : .portrait
            case .spreadsheet:
                self = .landscape
            case .quickLook(let url):
                switch url.pathExtension.lowercased() {
                case "pptx", "ppt", "ppsx", "pps", "key", "odp",
                     "xlsx", "xls", "xlsm", "csv", "tsv", "numbers", "ods":
                    self = .landscape
                case "docx", "doc", "dotx", "dot", "pages", "odt":
                    self = .portrait
                default:
                    return nil
                }
            default:
                return nil
            }
        }

        var size: NSSize {
            switch self {
            case .portrait: NSSize(width: 780, height: 990)
            case .landscape: NSSize(width: 1180, height: 740)
            }
        }

        func matches(_ size: NSSize) -> Bool {
            switch self {
            case .portrait: size.height > size.width
            case .landscape: size.width > size.height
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
            contentRect: Self.frame(for: layout, on: NSScreen.main),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: true
        )
        // Every document opens as a tab of the frontmost Lightview window.
        window.tabbingMode = .preferred
        window.tabbingIdentifier = "Lightview.document"
        window.minSize = NSSize(width: 360, height: 240)
        super.init(window: window)

        let frame = window.frame
        window.contentViewController = viewer
        window.setFrame(frame, display: false)
        if let provider = viewer as? ToolbarProviding {
            window.toolbar = provider.makeToolbar()
            window.toolbarStyle = .unified
        }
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
        guard let window, let layout,
              !window.styleMask.contains(.fullScreen), !window.isZoomed,
              !layout.matches(window.frame.size) else { return }
        window.setFrame(Self.frame(for: layout, on: window.screen, anchoredTo: window.frame), display: true)
    }

    private static func frame(for layout: Layout?, on screen: NSScreen?, anchoredTo frame: NSRect? = nil) -> NSRect {
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size: NSSize
        if let preferred = layout?.size {
            let scale = min(1, visible.width * 0.9 / preferred.width, visible.height * 0.9 / preferred.height)
            size = NSSize(width: preferred.width * scale, height: preferred.height * scale)
        } else {
            size = NSSize(width: min(960, visible.width * 0.9), height: min(1040, visible.height * 0.9))
        }
        let x = (frame?.midX ?? visible.midX) - size.width / 2
        let y = frame.map { $0.maxY - size.height } ?? visible.midY - size.height / 2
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
