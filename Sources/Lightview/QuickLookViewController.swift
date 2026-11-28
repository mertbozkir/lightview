import AppKit
import Quartz

/// Office, iWork, CSV and everything else, drawn by the system's Quick Look renderers. They run
/// out of process, so the heavy parsers never load into Lightview.
@MainActor
final class QuickLookViewController: NSViewController, ZoomActions {
    private let url: URL
    private let scrollView = NSScrollView()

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
        scrollView.documentView = preview
        scrollView.allowsMagnification = true
        scrollView.minMagnification = 0.5
        scrollView.maxMagnification = 4
        scrollView.drawsBackground = false
        view = scrollView
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        let size = scrollView.contentSize
        if scrollView.documentView?.frame.size != size {
            scrollView.documentView?.setFrameSize(size)
        }
    }

    func zoomIn(_ sender: Any?) { setMagnification(scrollView.magnification * 1.2) }
    func zoomOut(_ sender: Any?) { setMagnification(scrollView.magnification / 1.2) }
    func zoomActualSize(_ sender: Any?) { setMagnification(1) }
    func zoomToFit(_ sender: Any?) { setMagnification(1) }

    private func setMagnification(_ value: CGFloat) {
        let magnification = min(max(value, scrollView.minMagnification), scrollView.maxMagnification)
        scrollView.hasHorizontalScroller = magnification > 1
        scrollView.hasVerticalScroller = magnification > 1
        let viewport = scrollView.documentVisibleRect
        scrollView.setMagnification(magnification, centeredAt: NSPoint(x: viewport.midX, y: viewport.midY))
    }
}
