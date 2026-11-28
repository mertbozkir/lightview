import Foundation

/// One displayed cell. Values are formatted once while parsing so scrolling only draws strings.
public struct SheetCell: Sendable, Equatable {
    public var text: String
    public var isNumeric: Bool
    public var isBold: Bool

    public init(text: String, isNumeric: Bool = false, isBold: Bool = false) {
        self.text = text
        self.isNumeric = isNumeric
        self.isBold = isBold
    }
}

/// A row stored sparsely: most sheets leave many cells empty.
public struct SheetRow: Sendable, Equatable {
    public private(set) var columns: [Int] = []
    public private(set) var cells: [SheetCell] = []

    public init() {}

    /// Rows arrive in column order from both readers; out-of-order cells are inserted in place.
    public mutating func set(_ cell: SheetCell, at column: Int) {
        if let last = columns.last, column <= last {
            let index = columns.firstIndex { $0 >= column } ?? columns.count
            if index < columns.count, columns[index] == column {
                cells[index] = cell
            } else {
                columns.insert(column, at: index)
                cells.insert(cell, at: index)
            }
        } else {
            columns.append(column)
            cells.append(cell)
        }
    }

    public func cell(at column: Int) -> SheetCell? {
        var low = 0
        var high = columns.count - 1
        while low <= high {
            let mid = (low + high) / 2
            if columns[mid] == column { return cells[mid] }
            if columns[mid] < column { low = mid + 1 } else { high = mid - 1 }
        }
        return nil
    }

    public var lastColumn: Int { columns.last ?? -1 }
}

/// Rows of one sheet, appended in batches as the reader streams them.
public struct SheetBatch: Sendable {
    /// Zero-based row index paired with its cells.
    public var rows: [(index: Int, row: SheetRow)]
    /// Size the sheet declares up front, when it does, so the grid has its full extent at once.
    public var declaredRowCount: Int?
    public var declaredColumnCount: Int?
    /// Column widths in points, by zero-based column.
    public var columnWidths: [Int: Double]
}

public struct SheetInfo: Sendable, Equatable {
    public let name: String
    let path: String
}

public enum SpreadsheetError: LocalizedError {
    case unreadable(String)

    public var errorDescription: String? {
        switch self {
        case .unreadable(let reason): "The spreadsheet could not be read (\(reason))."
        }
    }
}

/// "A" → 0, "AB" → 27. Returns nil for anything that is not a column reference.
func columnIndex<S: StringProtocol>(letters: S) -> Int? {
    // Excel stops at XFD; longer runs would overflow.
    guard letters.utf8.count <= 3 else { return nil }
    var value = 0
    for scalar in letters.unicodeScalars {
        guard scalar.value >= 65, scalar.value <= 90 else { return nil }
        value = value * 26 + Int(scalar.value - 64)
    }
    return value == 0 ? nil : value - 1
}

/// "B12" → (row 11, column 1).
func cellReference(_ reference: String) -> (row: Int, column: Int)? {
    guard let split = reference.firstIndex(where: \.isNumber),
          let column = columnIndex(letters: reference[..<split]),
          let row = Int(reference[split...]), row > 0 else { return nil }
    return (row - 1, column)
}

/// 0 → "A", 27 → "AB".
public func columnName(_ index: Int) -> String {
    var index = index + 1
    var name = ""
    while index > 0 {
        let remainder = (index - 1) % 26
        name = String(UnicodeScalar(UInt8(65 + remainder))) + name
        index = (index - 1) / 26
    }
    return name
}
