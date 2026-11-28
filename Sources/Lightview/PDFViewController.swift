import AppKit
import PDFKit

/// PDFKit viewer: continuous pages, a thumbnail sidebar, toolbar search and zoom.
@MainActor
final class PDFViewController: NSSplitViewController, ZoomActions, ToolbarProviding, NSToolbarDelegate, NSSearchFieldDelegate {
    private let document: PDFDocument
    let pdfView = PDFView()
    private let thumbnails = PDFThumbnailView()
    private weak var searchField: NSSearchField?
    private var sidebarObservation: NSKeyValueObservation?

    private(set) var matches: [PDFSelection] = []
    private var matchIndex = 0
    private var activeQuery = ""
    private var observers: [NSObjectProtocol] = []

    private static let searchItem = NSToolbarItem.Identifier("search")
    private static let zoomItem = NSToolbarItem.Identifier("zoom")

    nonisolated static func opensWithSidebar(pageCount: Int) -> Bool { (2..<200).contains(pageCount) }

    init(document: PDFDocument) {
        self.document = document
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displaysPageBreaks = true
        pdfView.document = document

        thumbnails.thumbnailSize = NSSize(width: 96, height: 128)
        thumbnails.backgroundColor = .clear
        let sidebarContainer = NSView()
        sidebarContainer.addSubview(thumbnails)
        thumbnails.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            thumbnails.leadingAnchor.constraint(equalTo: sidebarContainer.leadingAnchor),
            thumbnails.trailingAnchor.constraint(equalTo: sidebarContainer.trailingAnchor),
            thumbnails.topAnchor.constraint(equalTo: sidebarContainer.safeAreaLayoutGuide.topAnchor),
            thumbnails.bottomAnchor.constraint(equalTo: sidebarContainer.bottomAnchor),
        ])
        let sidebarController = NSViewController()
        sidebarController.view = sidebarContainer
        let sidebar = NSSplitViewItem(sidebarWithViewController: sidebarController)
        sidebar.minimumThickness = 140
        sidebar.maximumThickness = 220
        sidebar.isCollapsed = !Self.opensWithSidebar(pageCount: document.pageCount)
        addSplitViewItem(sidebar)
        sidebarObservation = sidebar.observe(\.isCollapsed, options: [.initial, .new]) { [weak self] _, change in
            let collapsed = change.newValue ?? true
            MainActor.assumeIsolated {
                guard let self else { return }
                self.thumbnails.pdfView = collapsed ? nil : self.pdfView
            }
        }

        let main = NSViewController()
        main.view = pdfView
        addSplitViewItem(NSSplitViewItem(viewController: main))

        observers.append(NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: pdfView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updatePageSubtitle() }
        })
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        updatePageSubtitle()
        view.window?.makeFirstResponder(pdfView)
        if document.isLocked { askForPassword() }
    }

    isolated deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        document.cancelFindString()
    }

    private func updatePageSubtitle() {
        guard let window = view.window else { return }
        guard document.pageCount > 1, let page = pdfView.currentPage else {
            window.subtitle = ""
            return
        }
        window.subtitle = "Page \(document.index(for: page) + 1) of \(document.pageCount)"
    }

    private func askForPassword() {
        guard let window = view.window else { return }
        let alert = NSAlert()
        alert.messageText = "“\(window.title)” is password protected."
        alert.informativeText = "Enter the password to view it."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "Open")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard response == .alertFirstButtonReturn else { return }
                if self.document.unlock(withPassword: field.stringValue) {
                    self.pdfView.layoutDocumentView()
                    if self.thumbnails.pdfView != nil {
                        self.thumbnails.pdfView = self.pdfView
                    }
                } else {
                    self.askForPassword()
                }
            }
        }
    }

    // MARK: Zoom

    func zoomIn(_ sender: Any?) { pdfView.zoomIn(sender) }
    func zoomOut(_ sender: Any?) { pdfView.zoomOut(sender) }
    func zoomActualSize(_ sender: Any?) { pdfView.scaleFactor = 1 }
    func zoomToFit(_ sender: Any?) { pdfView.autoScales = true }

    @objc private func zoomSegment(_ sender: NSSegmentedControl) {
        sender.selectedSegment == 0 ? zoomOut(sender) : zoomIn(sender)
    }

    // MARK: Search

    /// Cmd-F / Cmd-G route here because PDFView has no find bar of its own.
    override func performTextFinderAction(_ sender: Any?) {
        let action = NSTextFinder.Action(rawValue: (sender as? NSMenuItem)?.tag ?? 0)
        switch action {
        case .nextMatch: step(by: 1)
        case .previousMatch: step(by: -1)
        case .setSearchString:
            if let selected = pdfView.currentSelection?.string, let searchField {
                searchField.stringValue = selected
                search(selected)
            }
        default:
            view.window?.makeFirstResponder(searchField)
        }
    }

    @objc private func searchFieldChanged(_ sender: NSSearchField) {
        let query = sender.stringValue
        if query == activeQuery, !matches.isEmpty {
            step(by: NSEvent.modifierFlags.contains(.shift) ? -1 : 1)
        } else {
            search(query)
        }
    }

    func search(_ query: String) {
        document.cancelFindString()
        activeQuery = query
        matches = []
        matchIndex = 0
        pdfView.highlightedSelections = nil
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        // Searching on the main thread with findString(_:withOptions:) would freeze on long PDFs;
        // the asynchronous search reports matches one by one.
        document.delegate = self
        document.beginFindString(query, withOptions: [.caseInsensitive, .diacriticInsensitive])
    }

    func step(by delta: Int) {
        guard !matches.isEmpty else { return }
        matchIndex = (matchIndex + delta + matches.count) % matches.count
        show(matches[matchIndex])
    }

    private func show(_ selection: PDFSelection) {
        pdfView.setCurrentSelection(selection, animate: false)
        pdfView.go(to: selection)
    }

    fileprivate func didFind(_ selection: PDFSelection) {
        selection.color = .findHighlightColor
        matches.append(selection)
        if matches.count == 1 { show(selection) }
    }

    fileprivate func didFinishFind() {
        pdfView.highlightedSelections = matches
        if matches.isEmpty { NSSound.beep() }
    }

    // MARK: Toolbar

    func makeToolbar() -> NSToolbar {
        let toolbar = NSToolbar(identifier: "Lightview.pdf")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        return toolbar
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace, Self.zoomItem, Self.searchItem]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch identifier {
        case Self.searchItem:
            let item = NSSearchToolbarItem(itemIdentifier: identifier)
            item.searchField.placeholderString = "Search"
            item.searchField.sendsWholeSearchString = true
            item.searchField.target = self
            item.searchField.action = #selector(searchFieldChanged(_:))
            searchField = item.searchField
            return item
        case Self.zoomItem:
            let control = NSSegmentedControl(images: [
                NSImage(systemSymbolName: "minus.magnifyingglass", accessibilityDescription: "Zoom Out")!,
                NSImage(systemSymbolName: "plus.magnifyingglass", accessibilityDescription: "Zoom In")!,
            ], trackingMode: .momentary, target: self, action: #selector(zoomSegment(_:)))
            let item = NSToolbarItem(itemIdentifier: identifier)
            item.view = control
            item.label = "Zoom"
            return item
        default:
            return nil
        }
    }
}

extension PDFViewController: PDFDocumentDelegate {
    // PDFKit delivers asynchronous find results on the main thread.
    nonisolated func didMatchString(_ instance: PDFSelection) {
        nonisolated(unsafe) let selection = instance
        MainActor.assumeIsolated { didFind(selection) }
    }

    nonisolated func documentDidEndDocumentFind(_ notification: Notification) {
        MainActor.assumeIsolated { didFinishFind() }
    }
}
