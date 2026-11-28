import AppKit
import LightviewCore

@MainActor
final class ViewerWindowController: NSWindowController {
    private let viewer: NSViewController

    init(content: LoadedContent) {
        switch content {
        case .pdf(let document): viewer = PDFViewController(document: document)
        case .markdown(let decoded): viewer = MarkdownViewController(source: decoded.text)
        case .richText(let text): viewer = TextViewController(text: .rich(text))
        case .plainText(let decoded): viewer = TextViewController(text: .plain(decoded.text))
        case .quickLook(let url): viewer = QuickLookViewController(url: url)
        }

        let window = NSWindow(
            contentRect: Self.initialFrame(),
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

    private static func initialFrame() -> NSRect {
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSSize(width: min(960, visible.width * 0.9), height: min(1040, visible.height * 0.9))
        return NSRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2, width: size.width, height: size.height)
    }
}

@MainActor
protocol ToolbarProviding {
    func makeToolbar() -> NSToolbar
}
