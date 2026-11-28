import Foundation

/// Reads an Office Open XML workbook: sheet names, shared strings and number styles up front, then
/// one sheet at a time, streamed in batches. Formulas show their cached values.
public final class XLSXReader: @unchecked Sendable {
    public let sheets: [SheetInfo]
    private let archive: ZipArchive
    private let sharedStrings: [String]
    private let styles: [CellStyle]
    private let date1904: Bool
    private let locale: Locale

    struct CellStyle {
        var format: CellFormat
        var bold: Bool
    }

    public init(url: URL, locale: Locale = .current) throws {
        archive = try ZipArchive(url: url)
        self.locale = locale
        let workbookPath = Self.officeDocumentPath(in: archive) ?? "xl/workbook.xml"
        guard archive.contains(workbookPath) else { throw SpreadsheetError.unreadable("no workbook part") }
        let base = (workbookPath as NSString).deletingLastPathComponent
        let relationshipsPath = (base as NSString).appendingPathComponent("_rels/\((workbookPath as NSString).lastPathComponent).rels")
        let relationships = archive.contains(relationshipsPath) ? try Self.relationships(archive.read(relationshipsPath), base: base) : [:]

        let workbook = try WorkbookParser.parse(archive.read(workbookPath))
        date1904 = workbook.date1904
        sheets = workbook.sheets.compactMap { sheet in
            relationships[sheet.relationshipID].map { SheetInfo(name: sheet.name, path: $0.target) }
        }
        guard !sheets.isEmpty else { throw SpreadsheetError.unreadable("no worksheets") }

        let stringsPath = relationships.values.first { $0.type.hasSuffix("/sharedStrings") }?.target ?? "\(base)/sharedStrings.xml"
        sharedStrings = archive.contains(stringsPath) ? try SharedStringsParser.parse(archive.read(stringsPath)) : []
        let stylesPath = relationships.values.first { $0.type.hasSuffix("/styles") }?.target ?? "\(base)/styles.xml"
        styles = archive.contains(stylesPath) ? try StylesParser.parse(archive.read(stylesPath), locale: locale) : []
    }

    /// Streams one sheet. `onBatch` runs on the calling thread; the first batch is small so the
    /// grid can draw while the rest parses. Stops early when the surrounding task is cancelled.
    public func readSheet(_ sheet: SheetInfo, onBatch: @escaping (SheetBatch) -> Void) throws {
        let data = try archive.read(sheet.path)
        let parser = SheetParser(
            sharedStrings: sharedStrings, styles: styles, date1904: date1904,
            general: CellFormat.generalFormatter(locale: locale), onBatch: onBatch
        )
        try parser.parse(data)
    }

    // MARK: Package structure

    struct Relationship {
        let type: String
        let target: String
    }

    private static func officeDocumentPath(in archive: ZipArchive) -> String? {
        guard archive.contains("_rels/.rels"), let data = try? archive.read("_rels/.rels"),
              let relationships = try? relationships(data, base: "") else { return nil }
        return relationships.values.first { $0.type.hasSuffix("/officeDocument") }?.target
    }

    static func relationships(_ data: Data, base: String) throws -> [String: Relationship] {
        var result: [String: Relationship] = [:]
        try XMLWalker.walk(data) { name, attributes in
            guard name == "Relationship", let id = attributes["Id"], let target = attributes["Target"] else { return }
            if attributes["TargetMode"] == "External" { return }
            let resolved: String
            if target.hasPrefix("/") {
                resolved = String(target.dropFirst())
            } else {
                resolved = ((base.isEmpty ? target : "\(base)/\(target)") as NSString).standardizingPath
            }
            result[id] = Relationship(type: attributes["Type"] ?? "", target: resolved)
        }
        return result
    }
}

// MARK: - XML helpers

private final class XMLWalker: NSObject, XMLParserDelegate {
    private let onStart: (String, [String: String]) -> Void

    private init(onStart: @escaping (String, [String: String]) -> Void) { self.onStart = onStart }

    static func walk(_ data: Data, onStart: @escaping (String, [String: String]) -> Void) throws {
        let walker = XMLWalker(onStart: onStart)
        let parser = XMLParser(data: data)
        parser.delegate = walker
        guard parser.parse() else { throw SpreadsheetError.unreadable(parser.parserError?.localizedDescription ?? "XML") }
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        onStart(localName(elementName), attributeDict)
    }
}

/// Element names without a namespace prefix: some writers emit `x:c` instead of `c`.
private func localName(_ name: String) -> String {
    guard let colon = name.firstIndex(of: ":") else { return name }
    return String(name[name.index(after: colon)...])
}

private enum WorkbookParser {
    struct Sheet {
        let name: String
        let relationshipID: String
    }

    static func parse(_ data: Data) throws -> (sheets: [Sheet], date1904: Bool) {
        var sheets: [Sheet] = []
        var date1904 = false
        try XMLWalker.walk(data) { name, attributes in
            switch name {
            case "sheet":
                let id = attributes.first { $0.key.hasSuffix(":id") || $0.key == "id" }?.value
                if let id, let sheetName = attributes["name"], attributes["state"] != "veryHidden" {
                    sheets.append(Sheet(name: sheetName, relationshipID: id))
                }
            case "workbookPr":
                date1904 = ["1", "true"].contains(attributes["date1904"] ?? "")
            default:
                break
            }
        }
        return (sheets, date1904)
    }
}

private final class SharedStringsParser: NSObject, XMLParserDelegate {
    private var strings: [String] = []
    private var current = ""
    private var inText = false
    private var phoneticDepth = 0

    static func parse(_ data: Data) throws -> [String] {
        let delegate = SharedStringsParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else { throw SpreadsheetError.unreadable("shared strings") }
        return delegate.strings
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        switch localName(elementName) {
        case "si": current = ""
        case "t": inText = phoneticDepth == 0
        case "rPh": phoneticDepth += 1
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inText { current += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        switch localName(elementName) {
        case "si": strings.append(current)
        case "t": inText = false
        case "rPh": phoneticDepth -= 1
        default: break
        }
    }
}

private enum StylesParser {
    static func parse(_ data: Data, locale: Locale) throws -> [XLSXReader.CellStyle] {
        var customFormats: [Int: String] = [:]
        var boldFonts: [Bool] = []
        var cellFormats: [(numberFormat: Int, font: Int)] = []
        var section = ""
        try XMLWalker.walk(data) { name, attributes in
            switch name {
            case "numFmt":
                if let id = attributes["numFmtId"].flatMap(Int.init), let code = attributes["formatCode"] {
                    customFormats[id] = code
                }
            case "fonts", "cellXfs", "cellStyleXfs", "dxfs":
                section = name
            case "font" where section == "fonts":
                boldFonts.append(false)
            case "b" where section == "fonts":
                if !boldFonts.isEmpty, !["0", "false"].contains(attributes["val"] ?? "") { boldFonts[boldFonts.count - 1] = true }
            case "xf" where section == "cellXfs":
                cellFormats.append((Int(attributes["numFmtId"] ?? "") ?? 0, Int(attributes["fontId"] ?? "") ?? 0))
            default:
                break
            }
        }
        var cache: [Int: CellFormat] = [:]
        return cellFormats.map { entry in
            let format = cache[entry.numberFormat] ?? {
                let made = customFormats[entry.numberFormat].map { CellFormat(code: $0, locale: locale) }
                    ?? CellFormat.builtIn(entry.numberFormat, locale: locale)
                cache[entry.numberFormat] = made
                return made
            }()
            return XLSXReader.CellStyle(format: format, bold: boldFonts.indices.contains(entry.font) && boldFonts[entry.font])
        }
    }
}

private final class SheetParser: NSObject, XMLParserDelegate {
    /// Excel's own limit. A file claiming more rows is hostile or broken; stop there.
    static let maxRows = 1_048_576

    private let sharedStrings: [String]
    private let styles: [XLSXReader.CellStyle]
    private let date1904: Bool
    private let general: NumberFormatter
    private let onBatch: (SheetBatch) -> Void

    private var batch: [(index: Int, row: SheetRow)] = []
    private var batchLimit = 200
    private var declaredRows: Int?
    private var declaredColumns: Int?
    private var widths: [Int: Double] = [:]
    private var sentHeader = false
    private var reachedRowLimit = false

    private var rowIndex = -1
    private var row = SheetRow()
    private var column = -1
    private var cellType = ""
    private var cellStyle = 0
    private var text = ""
    private var collecting = false
    private var phoneticDepth = 0

    init(sharedStrings: [String], styles: [XLSXReader.CellStyle], date1904: Bool, general: NumberFormatter, onBatch: @escaping (SheetBatch) -> Void) {
        self.sharedStrings = sharedStrings
        self.styles = styles
        self.date1904 = date1904
        self.general = general
        self.onBatch = onBatch
    }

    func parse(_ data: Data) throws {
        let parser = XMLParser(data: data)
        parser.delegate = self
        let finished = parser.parse()
        if Task.isCancelled { throw CancellationError() }
        guard finished || reachedRowLimit else { throw SpreadsheetError.unreadable(parser.parserError?.localizedDescription ?? "sheet XML") }
        flush()
    }

    private func flush() {
        guard !batch.isEmpty || !sentHeader else { return }
        onBatch(SheetBatch(rows: batch, declaredRowCount: declaredRows, declaredColumnCount: declaredColumns, columnWidths: sentHeader ? [:] : widths))
        sentHeader = true
        batch.removeAll(keepingCapacity: true)
        batchLimit = 5_000
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        switch localName(elementName) {
        case "row":
            if Task.isCancelled { parser.abortParsing(); return }
            rowIndex = attributeDict["r"].flatMap(Int.init).map { $0 - 1 } ?? rowIndex + 1
            if rowIndex >= Self.maxRows {
                reachedRowLimit = true
                parser.abortParsing()
            }
            row = SheetRow()
            column = -1
        case "c":
            column = attributeDict["r"].flatMap(cellReference)?.column ?? column + 1
            cellType = attributeDict["t"] ?? "n"
            cellStyle = attributeDict["s"].flatMap(Int.init) ?? 0
            text = ""
        case "v":
            text = ""
            collecting = true
        case "t":
            collecting = phoneticDepth == 0
        case "rPh":
            phoneticDepth += 1
        case "dimension":
            if let reference = attributeDict["ref"]?.split(separator: ":").last.map(String.init),
               let end = cellReference(reference) {
                declaredRows = end.row + 1
                declaredColumns = end.column + 1
            }
        case "col":
            if let min = attributeDict["min"].flatMap(Int.init), let max = attributeDict["max"].flatMap(Int.init),
               let width = attributeDict["width"].flatMap(Double.init), min >= 1, max >= min, max <= 16_384 {
                let hidden = ["1", "true"].contains(attributeDict["hidden"] ?? "")
                let points = hidden ? 0 : Swift.min(Swift.max(width * 7 + 10, 28), 600)
                for index in min...max { widths[index - 1] = points }
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if collecting { text += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        switch localName(elementName) {
        case "v", "t":
            collecting = false
        case "rPh":
            phoneticDepth -= 1
        case "c":
            if (0..<16_384).contains(column), let cell = makeCell() { row.set(cell, at: column) }
        case "row":
            if rowIndex >= 0, !row.cells.isEmpty { batch.append((rowIndex, row)) }
            if batch.count >= batchLimit { flush() }
        default:
            break
        }
    }

    private func makeCell() -> SheetCell? {
        guard !text.isEmpty else { return nil }
        let style = styles.indices.contains(cellStyle) ? styles[cellStyle] : nil
        let bold = style?.bold ?? false
        switch cellType {
        case "s":
            guard let index = Int(text), sharedStrings.indices.contains(index) else { return nil }
            return SheetCell(text: sharedStrings[index], isBold: bold)
        case "b":
            return SheetCell(text: text == "1" ? "TRUE" : "FALSE", isNumeric: true, isBold: bold)
        case "str", "inlineStr", "e", "d":
            return SheetCell(text: text, isBold: bold)
        default:
            guard let value = Double(text) else { return SheetCell(text: text, isBold: bold) }
            let format = style?.format ?? .general
            return SheetCell(text: format.format(value, date1904: date1904, general: general), isNumeric: true, isBold: bold)
        }
    }
}
