import AppKit
import LightviewCore

/// Markdown opens rendered; "Edit Source" swaps in a plain-text editor on the same source.
///
/// Both children stay alive once created: the editor's undo stack points at its text storage, so
/// dropping it on every switch would leave dangling undo actions.
@MainActor
final class MarkdownViewController: NSViewController, ZoomActions, EditableTextProviding, ToolbarProviding, NSToolbarDelegate, NSMenuItemValidation {
    private var source: String
    private var rendered: TextViewController?
    private var editor: TextViewController?
    private weak var modeControl: NSSegmentedControl?
    private(set) var isShowingSource = false

    private static let modeItem = NSToolbarItem.Identifier("markdownMode")

    init(source: String) {
        self.source = source
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func loadView() {
        view = NSView()
        show(source: false)
    }

    var currentText: String { editor?.string ?? source }

    /// The view Print uses: the rendered page, or the source while editing it.
    var printableView: NSTextView? { (isShowingSource ? editor : rendered)?.textView }

    @objc func toggleMarkdownSource(_ sender: Any?) {
        show(source: !isShowingSource)
    }

    @objc private func modeChanged(_ sender: NSSegmentedControl) {
        show(source: sender.selectedSegment == 1)
    }

    func show(source showSource: Bool) {
        let next: TextViewController
        if showSource {
            next = editor ?? TextViewController(text: .plain(source))
            editor = next
        } else {
            source = currentText
            rendered?.view.removeFromSuperview()
            rendered?.removeFromParent()
            next = TextViewController(text: .rich(MarkdownRenderer.render(source)))
            rendered = next
        }
        children.filter { $0 !== next }.forEach { $0.view.removeFromSuperview() }
        if next.parent == nil { addChild(next) }
        next.view.frame = view.bounds
        next.view.autoresizingMask = [.width, .height]
        view.addSubview(next.view)
        isShowingSource = showSource
        modeControl?.selectedSegment = showSource ? 1 : 0
        view.window?.makeFirstResponder(next.textView)
    }

    private var active: TextViewController? { isShowingSource ? editor : rendered }

    func zoomIn(_ sender: Any?) { active?.zoomIn(sender) }
    func zoomOut(_ sender: Any?) { active?.zoomOut(sender) }
    func zoomActualSize(_ sender: Any?) { active?.zoomActualSize(sender) }
    func zoomToFit(_ sender: Any?) { active?.zoomToFit(sender) }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleMarkdownSource(_:)) {
            item.title = isShowingSource ? "Show Preview" : "Edit Source"
        }
        return true
    }

    // MARK: Toolbar

    func makeToolbar() -> NSToolbar {
        let toolbar = NSToolbar(identifier: "Lightview.markdown")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        return toolbar
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Self.modeItem]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard identifier == Self.modeItem else { return nil }
        let control = NSSegmentedControl(images: [
            NSImage(systemSymbolName: "eye", accessibilityDescription: "Preview")!,
            NSImage(systemSymbolName: "pencil", accessibilityDescription: "Edit Source")!,
        ], trackingMode: .selectOne, target: self, action: #selector(modeChanged(_:)))
        control.setToolTip("Preview", forSegment: 0)
        control.setToolTip("Edit Source", forSegment: 1)
        control.selectedSegment = isShowingSource ? 1 : 0
        modeControl = control
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.view = control
        item.label = "Mode"
        return item
    }
}
