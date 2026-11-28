import Foundation

/// Anything the sheet grid can show: a list of sheets, each streamed in batches.
public protocol SpreadsheetSource: AnyObject, Sendable {
    var sheets: [SheetInfo] { get }
    func readSheet(_ sheet: SheetInfo, onBatch: @escaping (SheetBatch) -> Void) throws
}

extension XLSXReader: SpreadsheetSource {}

/// RFC 4180 CSV and TSV. The delimiter is a tab for .tsv, otherwise whichever of comma,
/// semicolon or tab appears most in the first line (semicolons are common in Turkish and
/// German exports, where the comma is the decimal separator).
public final class CSVReader: SpreadsheetSource, @unchecked Sendable {
    public let sheets: [SheetInfo]
    private let url: URL
    private let delimiter: UInt8?

    public init(url: URL) {
        self.url = url
        sheets = [SheetInfo(name: url.deletingPathExtension().lastPathComponent, path: "")]
        delimiter = url.pathExtension.lowercased() == "tsv" ? UInt8(ascii: "\t") : nil
    }

    public func readSheet(_ sheet: SheetInfo, onBatch: @escaping (SheetBatch) -> Void) throws {
        let text = TextDecoding.decode(try Data(contentsOf: url, options: .mappedIfSafe))
        Self.parse(Array(text.utf8), delimiter: delimiter, onBatch: onBatch)
        if Task.isCancelled { throw CancellationError() }
    }

    static func detectDelimiter(_ bytes: [UInt8]) -> UInt8 {
        var counts: [UInt8: Int] = [UInt8(ascii: ","): 0, UInt8(ascii: ";"): 0, UInt8(ascii: "\t"): 0]
        var quoted = false
        for byte in bytes.prefix(65_536) {
            if byte == UInt8(ascii: "\"") { quoted.toggle() }
            if quoted { continue }
            if byte == UInt8(ascii: "\n") { break }
            counts[byte]? += 1
        }
        let best = counts.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }!
        return best.value > 0 ? best.key : UInt8(ascii: ",")
    }

    static func parse(_ bytes: [UInt8], delimiter: UInt8?, onBatch: (SheetBatch) -> Void) {
        let separator = delimiter ?? detectDelimiter(bytes)
        let quote = UInt8(ascii: "\"")
        let newline = UInt8(ascii: "\n")
        let carriageReturn = UInt8(ascii: "\r")

        var rows: [(index: Int, row: SheetRow)] = []
        var batchLimit = 200
        var sentFirst = false
        var row = SheetRow()
        var rowIndex = 0
        var column = 0
        var maxColumn = 0
        var field: [UInt8] = []
        var index = bytes.startIndex

        func endField() {
            if !field.isEmpty {
                let text = String(decoding: field, as: UTF8.self)
                row.set(SheetCell(text: text, isNumeric: looksNumeric(text)), at: column)
                maxColumn = max(maxColumn, column + 1)
            }
            field.removeAll(keepingCapacity: true)
            column += 1
        }

        func endRow() {
            endField()
            if !row.cells.isEmpty { rows.append((rowIndex, row)) }
            row = SheetRow()
            rowIndex += 1
            column = 0
            if rows.count >= batchLimit {
                onBatch(SheetBatch(rows: rows, declaredRowCount: nil, declaredColumnCount: maxColumn, columnWidths: [:]))
                sentFirst = true
                rows.removeAll(keepingCapacity: true)
                batchLimit = 5_000
            }
        }

        while index < bytes.endIndex {
            let byte = bytes[index]
            if byte == quote, field.isEmpty {
                index += 1
                while index < bytes.endIndex {
                    if bytes[index] == quote {
                        if index + 1 < bytes.endIndex, bytes[index + 1] == quote {
                            field.append(quote)
                            index += 2
                            continue
                        }
                        index += 1
                        break
                    }
                    field.append(bytes[index])
                    index += 1
                }
                continue
            }
            switch byte {
            case separator:
                endField()
            case newline:
                endRow()
                if rowIndex % 1_024 == 0, Task.isCancelled { return }
            case carriageReturn:
                endRow()
                if rowIndex % 1_024 == 0, Task.isCancelled { return }
                if index + 1 < bytes.endIndex, bytes[index + 1] == newline { index += 1 }
            default:
                field.append(byte)
            }
            index += 1
        }
        if !field.isEmpty || !row.cells.isEmpty || column > 0 { endRow() }
        if !rows.isEmpty || !sentFirst {
            onBatch(SheetBatch(rows: rows, declaredRowCount: nil, declaredColumnCount: maxColumn, columnWidths: [:]))
        }
    }

    private static func looksNumeric(_ text: String) -> Bool {
        guard let first = text.utf8.first, first == UInt8(ascii: "-") || first == UInt8(ascii: "+") || (48...57).contains(first) || first == UInt8(ascii: ".") else { return false }
        // Double also parses hex ("0x1F"), which a sheet shows as text.
        return !text.contains(where: { $0 == "x" || $0 == "X" }) && Double(text) != nil
    }
}
