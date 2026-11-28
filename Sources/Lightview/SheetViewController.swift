import AppKit
import LightviewCore

/// XLSX, CSV and TSV in a grid that reads like Numbers: a readable system font, column letters,
/// row numbers and light grid lines. The workbook parses off the main thread and the first rows
/// draw before the rest arrive. Anything the reader can't open falls back to Quick Look.
@MainActor
final class SheetViewController: NSViewController, ZoomActions, NSTableViewDataSource, NSTableViewDelegate, NSMenuItemValidation {
    enum LoadState: Equatable {
        case opening
        case loading
        case loaded
        case partial(String)
        case fallback
    }

    private static let baseFontSize: CGFloat = 13
    private static let defaultColumnWidth: CGFloat = 96
    private static let maxColumns = 1_000

    private let url: URL
    private var source: SpreadsheetSource?
    private(set) var loadState = LoadState.opening
    private(set) var selectedSheet = 0
    private var generation = 0
    private var loadTask: Task<Void, Never>?
    private var loadStarted = ContinuousClock.now
    private(set) var firstRowsAfter: Duration?
    private(set) var finishedAfter: Duration?

    private var rows: [Int: SheetRow] = [:]
    private var dataRowCount = 0
    private var declaredRowCount = 0
    private var dataColumnCount = 0
    private var declaredColumnCount = 0
    private var explicitWidths: [Int: CGFloat] = [:]
    private var measuredWidths: [Int: CGFloat] = [:]
    private var fillRows = 0
    private var fontSize = SheetViewController.baseFontSize

    private let tableView = NSTableView()
    private let scrollView = NSScrollView()
    private let tabs = NSSegmentedControl()
    private let tabScroller = NSScrollView()
    private let status = NSTextField(labelWithString: "")
    private var fallback: QuickLookViewController?
    private var closeObserver: NSObjectProtocol?
    private var reloadPending = false
    private var fittedWindow = false

    init(url: URL) {
        self.url = url
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: View

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 1180, height: 740))

        tableView.style = .plain
        tableView.headerView = SheetHeaderView()
        // Row views draw the vertical lines so they can leave them out under text that spills over.
        tableView.gridStyleMask = [.solidHorizontalGridLineMask]
        tableView.gridColor = .separatorColor
        tableView.intercellSpacing = NSSize(width: 1, height: 1)
        tableView.backgroundColor = .textBackgroundColor
        tableView.columnAutoresizingStyle = .noColumnAutoresizing
        tableView.allowsColumnReordering = false
        tableView.allowsMultipleSelection = true
        tableView.allowsEmptySelection = true
        tableView.rowHeight = rowHeight
        tableView.dataSource = self
        tableView.delegate = self
        let header = SheetColumn(index: -1)
        header.title = ""
        header.width = 44
        header.minWidth = 36
        header.resizingMask = []
        tableView.addTableColumn(header)

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.backgroundColor = .textBackgroundColor
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        let bar = NSVisualEffectView()
        bar.material = .headerView
        bar.blendingMode = .withinWindow
        bar.translatesAutoresizingMaskIntoConstraints = false

        tabs.segmentStyle = .automatic
        tabs.trackingMode = .selectOne
        tabs.target = self
        tabs.action = #selector(selectSheet(_:))
        tabs.controlSize = .regular
        tabScroller.documentView = tabs
        tabScroller.hasHorizontalScroller = false
        tabScroller.hasVerticalScroller = false
        tabScroller.drawsBackground = false
        tabScroller.isHidden = true
        tabScroller.translatesAutoresizingMaskIntoConstraints = false

        status.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor
        status.alignment = .right
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.translatesAutoresizingMaskIntoConstraints = false

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(bar)
        bar.addSubview(tabScroller)
        bar.addSubview(status)
        root.addSubview(divider)
        root.addSubview(scrollView)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor),
            bar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: 34),
            tabScroller.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 10),
            tabScroller.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            tabScroller.heightAnchor.constraint(equalToConstant: 26),
            tabScroller.trailingAnchor.constraint(lessThanOrEqualTo: status.leadingAnchor, constant: -12),
            status.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -14),
            status.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            status.widthAnchor.constraint(greaterThanOrEqualToConstant: 160),
            divider.topAnchor.constraint(equalTo: bar.bottomAnchor),
            divider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: divider.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        let tabWidth = tabScroller.widthAnchor.constraint(equalTo: tabs.widthAnchor)
        tabWidth.priority = .defaultHigh
        tabWidth.isActive = true
        view = root
        open()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        fillViewport()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        guard closeObserver == nil, let window = view.window else { return }
        // Closing the tab stops a large parse instead of letting it finish for nobody. A tab that is
        // only hidden behind another keeps loading.
        closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.loadTask?.cancel() }
        }
    }

    private var rowHeight: CGFloat { (fontSize * 1.7).rounded() }
    private var regularFont: NSFont { .monospacedDigitSystemFont(ofSize: fontSize, weight: .regular) }
    private var boldFont: NSFont { .monospacedDigitSystemFont(ofSize: fontSize, weight: .semibold) }
    private var widthScale: CGFloat { fontSize / Self.baseFontSize }

    // MARK: Loading

    private func open() {
        let url = url
        let target = WeakTarget(self)
        loadStarted = .now
        loadTask = Task.detached(priority: .userInitiated) {
            do {
                let source: SpreadsheetSource = ["csv", "tsv"].contains(url.pathExtension.lowercased())
                    ? CSVReader(url: url) : try XLSXReader(url: url)
                DispatchQueue.main.async { MainActor.assumeIsolated { target.value?.didOpen(source) } }
            } catch {
                DispatchQueue.main.async { MainActor.assumeIsolated { target.value?.fallBack() } }
            }
        }
    }

    private func didOpen(_ source: SpreadsheetSource) {
        self.source = source
        tabs.segmentCount = source.sheets.count
        for (index, sheet) in source.sheets.enumerated() {
            tabs.setLabel(sheet.name, forSegment: index)
        }
        tabs.sizeToFit()
        tabScroller.isHidden = source.sheets.count < 2
        load(sheet: 0)
    }

    @objc private func selectSheet(_ sender: NSSegmentedControl) {
        guard sender.selectedSegment >= 0, sender.selectedSegment != selectedSheet else { return }
        load(sheet: sender.selectedSegment)
    }

    func load(sheet index: Int) {
        guard let source, source.sheets.indices.contains(index) else { return }
        loadTask?.cancel()
        generation += 1
        selectedSheet = index
        tabs.selectedSegment = index
        resetModel()
        loadState = .loading
        status.stringValue = "Loading…"
        loadStarted = .now

        let sheet = source.sheets[index]
        let generation = generation
        let target = WeakTarget(self)
        loadTask = Task.detached(priority: .userInitiated) {
            var delivered = false
            do {
                try source.readSheet(sheet) { batch in
                    delivered = true
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { target.value?.apply(batch, generation: generation) }
                    }
                }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { target.value?.finish(generation: generation, failure: nil) }
                }
            } catch is CancellationError {
            } catch {
                let reason = error.localizedDescription
                let hadRows = delivered
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        // An unreadable first sheet means the workbook is beyond this reader; a later
                        // sheet failing (a chart sheet, say) shouldn't take the readable ones with it.
                        if !hadRows, index == 0, target.value?.isFirstLoad == true {
                            target.value?.fallBack(generation: generation)
                        } else {
                            target.value?.finish(generation: generation, failure: reason)
                        }
                    }
                }
            }
        }
    }

    private func resetModel() {
        rows.removeAll()
        dataRowCount = 0
        declaredRowCount = 0
        dataColumnCount = 0
        declaredColumnCount = 0
        explicitWidths.removeAll()
        measuredWidths.removeAll()
        firstRowsAfter = nil
        finishedAfter = nil
        for column in tableView.tableColumns.dropFirst() { tableView.removeTableColumn(column) }
        tableView.deselectAll(nil)
        tableView.reloadData()
    }

    private func apply(_ batch: SheetBatch, generation: Int) {
        guard generation == self.generation else { return }
        let isFirst = firstRowsAfter == nil
        if isFirst { firstRowsAfter = ContinuousClock.now - loadStarted }
        if let declared = batch.declaredRowCount { declaredRowCount = declared }
        if let declared = batch.declaredColumnCount { declaredColumnCount = declared }
        for (column, width) in batch.columnWidths { explicitWidths[column] = CGFloat(width) }

        var lastColumn = dataColumnCount - 1
        for (index, row) in batch.rows {
            rows[index] = row
            dataRowCount = max(dataRowCount, index + 1)
            lastColumn = max(lastColumn, row.lastColumn)
        }
        dataColumnCount = lastColumn + 1
        if isFirst {
            measureColumns(batch.rows)
            resizeExistingColumns()
        }

        // A declared size is only a hint: some writers claim the whole sheet (A1:XFD1048576).
        let columns = declaredColumnCount <= 200 ? max(dataColumnCount, declaredColumnCount) : dataColumnCount
        ensureColumns(min(columns, Self.maxColumns))
        updateRowHeaderWidth()
        tableView.noteNumberOfRowsChanged()
        tableView.reloadData()
        if isFirst {
            // The clip view's origin sits under the column header; scroll by row so row 1 shows.
            tableView.scrollRowToVisible(0)
            tableView.scrollColumnToVisible(0)
            fitWindowToSmallSheet()
        }
        status.stringValue = "Loading… \(dataRowCount.formatted()) rows"
    }

    private func finish(generation: Int, failure: String?) {
        guard generation == self.generation else { return }
        finishedAfter = ContinuousClock.now - loadStarted
        declaredRowCount = 0
        tableView.noteNumberOfRowsChanged()
        fillViewport()
        let size = "\(dataRowCount.formatted()) rows × \(dataColumnCount.formatted()) columns"
        if let failure {
            loadState = .partial(failure)
            status.stringValue = "\(size) · the rest couldn’t be read"
            status.toolTip = failure
        } else {
            loadState = .loaded
            status.stringValue = dataColumnCount > Self.maxColumns ? "\(size) · first \(Self.maxColumns) shown" : size
            status.toolTip = nil
        }
    }

    private var isFirstLoad: Bool { generation == 1 }

    private func fallBack(generation: Int? = nil) {
        guard fallback == nil, generation == nil || generation == self.generation else { return }
        loadTask?.cancel()
        loadState = .fallback
        let quickLook = QuickLookViewController(url: url)
        fallback = quickLook
        addChild(quickLook)
        for subview in view.subviews { subview.isHidden = true }
        quickLook.view.frame = view.bounds
        quickLook.view.autoresizingMask = [.width, .height]
        view.addSubview(quickLook.view)
    }

    // MARK: Columns

    private func measureColumns(_ sample: [(index: Int, row: SheetRow)]) {
        let regular: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: Self.baseFontSize, weight: .regular)]
        let bold: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: Self.baseFontSize, weight: .semibold)]
        for (_, row) in sample.prefix(200) {
            for (column, cell) in zip(row.columns, row.cells) where explicitWidths[column] == nil {
                let text = cell.text.count > 80 ? String(cell.text.prefix(80)) : cell.text
                let width = (text as NSString).size(withAttributes: cell.isBold ? bold : regular).width + 16
                measuredWidths[column] = max(measuredWidths[column] ?? 0, min(width, 360))
            }
        }
    }

    private func baseWidth(of column: Int) -> CGFloat {
        if let explicit = explicitWidths[column] { return explicit * 1.15 }
        return max(measuredWidths[column] ?? Self.defaultColumnWidth, 56)
    }

    /// Filler columns made before the first rows arrived take the sheet's own widths.
    private func resizeExistingColumns() {
        for case let column as SheetColumn in tableView.tableColumns where column.index >= 0 {
            let width = baseWidth(of: column.index)
            column.isHidden = width == 0
            if width > 0 { column.width = width * widthScale }
        }
    }

    private func ensureColumns(_ count: Int) {
        var existing = tableView.numberOfColumns - 1
        while existing < count {
            let column = SheetColumn(index: existing)
            column.title = columnName(existing)
            column.headerCell.alignment = .center
            column.minWidth = 24
            column.maxWidth = 2_000
            let width = baseWidth(of: existing)
            column.width = width * widthScale
            column.isHidden = width == 0
            tableView.addTableColumn(column)
            existing += 1
        }
    }

    /// A freshly opened window shrinks to a sheet smaller than it, instead of showing empty cells.
    private func fitWindowToSmallSheet() {
        guard !fittedWindow, let window = view.window else { return }
        fittedWindow = true
        guard (window.tabbedWindows?.count ?? 1) <= 1,
              !window.styleMask.contains(.fullScreen), !window.isZoomed else { return }
        let spacing = tableView.intercellSpacing
        let columns = tableView.tableColumns.prefix(dataColumnCount + 1).filter { !$0.isHidden }
        let scroller = NSScroller.preferredScrollerStyle == .legacy ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        let width = columns.reduce(0) { $0 + $1.width + spacing.width } + scroller
        let rowCount = CGFloat(max(dataRowCount, declaredRowCount))
        let topBar = view.bounds.height - scrollView.frame.height
        let header = tableView.headerView?.frame.height ?? 0
        let height = topBar + header + rowCount * (rowHeight + spacing.height) + spacing.height + 2
        let content = window.contentLayoutRect.size
        let fitted = NSSize(width: min(content.width, max(width, 480)).rounded(.up), height: min(content.height, max(height, 260)).rounded(.up))
        guard fitted != content else { return }
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: fitted))
        frame.origin = NSPoint(x: window.frame.midX - frame.width / 2, y: window.frame.maxY - frame.height)
        window.setFrame(frame, display: true)
    }

    /// Empty rows and columns past the data, so a small sheet still reads as a sheet.
    private func fillViewport() {
        guard fallback == nil, isViewLoaded else { return }
        let visible = scrollView.contentSize
        let wanted = Int(visible.height / (rowHeight + 1)) + 1
        if wanted != fillRows {
            fillRows = wanted
            tableView.noteNumberOfRowsChanged()
        }
        let used = tableView.tableColumns.reduce(0) { $0 + ($1.isHidden ? 0 : $1.width + 1) }
        if used < visible.width, tableView.numberOfColumns - 1 < Self.maxColumns {
            let extra = Int(((visible.width - used) / (Self.defaultColumnWidth * widthScale + 1)).rounded(.up))
            ensureColumns(tableView.numberOfColumns - 1 + extra)
        }
    }

    private func updateRowHeaderWidth() {
        guard let header = tableView.tableColumns.first else { return }
        let digits = String(max(dataRowCount, declaredRowCount, 1)).count
        let width = max(44, CGFloat(digits) * fontSize * 0.62 + 18)
        if abs(header.width - width) > 0.5 { header.width = width }
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int {
        let declared = declaredRowCount <= 1_048_576 ? declaredRowCount : 0
        return max(dataRowCount, declared, fillRows)
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let column = tableColumn as? SheetColumn else { return nil }
        let identifier = NSUserInterfaceItemIdentifier(column.index < 0 ? "row" : "cell")
        let view = tableView.makeView(withIdentifier: identifier, owner: nil) as? GridCellView ?? {
            let made = GridCellView()
            made.identifier = identifier
            return made
        }()
        if column.index < 0 {
            view.configure(text: String(row + 1), font: regularFont, alignment: .center, isHeader: true)
        } else if let data = rows[row], let cell = data.cell(at: column.index) {
            // Text that runs into empty neighbours is drawn by the row view, across those cells.
            let overflows = overflowEnd(in: data, column: column.index, cell: cell) != nil
            view.configure(text: cell.text, font: cell.isBold ? boldFont : regularFont, alignment: cell.isNumeric ? .right : .left, isHeader: false, drawsText: !overflows)
        } else {
            view.configure(text: "", font: regularFont, alignment: .left, isHeader: false)
        }
        return view
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let identifier = NSUserInterfaceItemIdentifier("rowView")
        let view = tableView.makeView(withIdentifier: identifier, owner: nil) as? SheetRowView ?? {
            let made = SheetRowView()
            made.identifier = identifier
            return made
        }()
        view.owner = self
        view.row = row
        view.needsDisplay = true
        return view
    }

    func tableViewColumnDidResize(_ notification: Notification) {
        // Overflow depends on widths. One reload per run-loop turn, however many columns changed.
        guard !reloadPending else { return }
        reloadPending = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.reloadPending = false
                self?.tableView.reloadData()
            }
        }
    }

    // MARK: Overflow

    /// Like Excel and Numbers, left-aligned text that doesn't fit spills into the empty cells to its
    /// right. Returns the last column it covers, or nil when the text fits or can't spill.
    fileprivate func overflowEnd(in row: SheetRow, column: Int, cell: SheetCell) -> Int? {
        guard !cell.isNumeric, row.cell(at: column + 1) == nil, column + 2 < tableView.numberOfColumns else { return nil }
        let font = cell.isBold ? boldFont : regularFont
        let needed = (cell.text as NSString).size(withAttributes: [.font: font]).width + 12
        var available = width(ofColumn: column)
        guard needed > available else { return nil }
        var end = column
        var next = column + 1
        while available < needed, next + 1 < tableView.numberOfColumns, row.cell(at: next) == nil, next - column <= 30 {
            available += width(ofColumn: next) + 1
            end = next
            next += 1
        }
        return end > column ? end : nil
    }

    private func width(ofColumn column: Int) -> CGFloat {
        let tableColumn = tableView.tableColumns[column + 1]
        return tableColumn.isHidden ? 0 : tableColumn.width
    }

    fileprivate func drawGridAndOverflow(row: Int, in rowView: SheetRowView, dirtyRect: NSRect) {
        let emphasized = rowView.isSelected && rowView.isEmphasized
        var hiddenLines = IndexSet()
        if let data = rows[row] {
            for (column, cell) in zip(data.columns, data.cells) {
                guard let end = overflowEnd(in: data, column: column, cell: cell) else { continue }
                hiddenLines.insert(integersIn: (column + 1)...end)
                let first = tableView.rect(ofColumn: column + 1)
                let last = tableView.rect(ofColumn: end + 1)
                let span = NSRect(x: first.minX, y: 0, width: last.maxX - first.minX - 1, height: rowView.bounds.height - 1)
                GridCellView.drawText(cell.text, font: cell.isBold ? boldFont : regularFont, alignment: .left,
                                      color: emphasized ? .alternateSelectedControlTextColor : .labelColor, in: span)
            }
        }
        tableView.gridColor.setFill()
        for index in tableView.columnIndexes(in: dirtyRect) where !hiddenLines.contains(index) && !tableView.tableColumns[index].isHidden {
            let rect = tableView.rect(ofColumn: index)
            NSRect(x: rect.maxX - 1, y: dirtyRect.minY, width: 1, height: dirtyRect.height).fill()
        }
    }

    /// The text a cell shows, for tests and Copy.
    func text(row: Int, column: Int) -> String? {
        rows[row]?.cell(at: column)?.text
    }

    var sheetNames: [String] { source?.sheets.map(\.name) ?? [] }
    var rowCount: Int { dataRowCount }
    var columnCount: Int { dataColumnCount }

    // MARK: Copy and zoom

    @objc func copy(_ sender: Any?) {
        let selected = tableView.selectedRowIndexes
        guard !selected.isEmpty else { return }
        let width = dataColumnCount
        let lines = selected.map { row in
            (0..<width).map { column in
                (text(row: row, column: column) ?? "").replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ")
            }.joined(separator: "\t")
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(copy(_:)) { return fallback == nil && !tableView.selectedRowIndexes.isEmpty }
        return true
    }

    func zoomIn(_ sender: Any?) { fallback?.zoomIn(sender) ?? setFontSize(fontSize + 2) }
    func zoomOut(_ sender: Any?) { fallback?.zoomOut(sender) ?? setFontSize(fontSize - 2) }
    func zoomActualSize(_ sender: Any?) { fallback?.zoomActualSize(sender) ?? setFontSize(Self.baseFontSize) }
    func zoomToFit(_ sender: Any?) { fallback?.zoomToFit(sender) ?? setFontSize(Self.baseFontSize) }

    private func setFontSize(_ size: CGFloat) {
        let clamped = min(max(size, 9), 29)
        guard clamped != fontSize else { return }
        fontSize = clamped
        tableView.rowHeight = rowHeight
        resizeExistingColumns()
        updateRowHeaderWidth()
        fillViewport()
        tableView.reloadData()
    }
}

/// Batches arrive from a background parse; the controller may be gone by then.
private final class WeakTarget: @unchecked Sendable {
    weak var value: SheetViewController?
    init(_ value: SheetViewController) { self.value = value }
}

private final class SheetColumn: NSTableColumn {
    /// Zero-based sheet column, or -1 for the row numbers.
    let index: Int

    init(index: Int) {
        self.index = index
        super.init(identifier: NSUserInterfaceItemIdentifier("c\(index)"))
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

private final class SheetHeaderView: NSTableHeaderView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        self.frame.size.height = 24
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

private final class SheetRowView: NSTableRowView {
    weak var owner: SheetViewController?
    var row = 0

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        owner?.drawGridAndOverflow(row: row, in: self, dirtyRect: dirtyRect)
    }
}

/// Draws its string directly: thousands of reused cells scroll faster than NSTextFields.
private final class GridCellView: NSTableCellView {
    private static let paragraphs: [NSTextAlignment: NSParagraphStyle] = {
        var styles: [NSTextAlignment: NSParagraphStyle] = [:]
        for alignment in [NSTextAlignment.left, .right, .center] {
            let style = NSMutableParagraphStyle()
            style.alignment = alignment
            style.lineBreakMode = .byTruncatingTail
            styles[alignment] = style
        }
        return styles
    }()

    private var text = ""
    private var font = NSFont.systemFont(ofSize: 13)
    private var alignment = NSTextAlignment.left
    private var isHeader = false

    override var isFlipped: Bool { true }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { needsDisplay = true }
    }

    func configure(text: String, font: NSFont, alignment: NSTextAlignment, isHeader: Bool, drawsText: Bool = true) {
        self.text = drawsText ? text : ""
        self.font = font
        self.alignment = alignment
        self.isHeader = isHeader
        setAccessibilityElement(!text.isEmpty)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(text)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if isHeader, backgroundStyle != .emphasized {
            NSColor.labelColor.withAlphaComponent(0.045).setFill()
            bounds.fill()
        }
        guard !text.isEmpty else { return }
        let color: NSColor = backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : (isHeader ? .secondaryLabelColor : .labelColor)
        Self.drawText(text, font: font, alignment: alignment, color: color, in: bounds)
    }

    static func drawText(_ text: String, font: NSFont, alignment: NSTextAlignment, color: NSColor, in bounds: NSRect) {
        let lineHeight = ceil(font.ascender - font.descender)
        let rect = NSRect(x: bounds.minX + 6, y: bounds.minY + ((bounds.height - lineHeight) / 2).rounded(), width: max(bounds.width - 12, 0), height: lineHeight)
        let single = text.contains("\n") ? text.replacingOccurrences(of: "\n", with: " ") : text
        (single as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: [
            .font: font, .foregroundColor: color, .paragraphStyle: paragraphs[alignment]!,
        ])
    }
}
