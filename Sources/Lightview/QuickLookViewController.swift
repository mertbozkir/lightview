import AppKit
import Quartz

/// Office, iWork, CSV and everything else, drawn by the system's Quick Look renderers. They run
/// out of process, so the heavy parsers never load into Lightview.
@MainActor
final class QuickLookViewController: NSViewController {
    private let url: URL
    private var preview: QLPreviewView?

    init(url: URL) {
        self.url = url
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func loadView() {
        let preview = QLPreviewView(frame: NSRect(x: 0, y: 0, width: 900, height: 700), style: .normal)!
        preview.autostarts = true
        preview.shouldCloseWithWindow = true
        preview.previewItem = url as NSURL
        self.preview = preview
        view = preview
    }
}
