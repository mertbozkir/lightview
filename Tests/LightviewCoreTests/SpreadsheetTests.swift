import Foundation
import Testing
@testable import LightviewCore

/// Builds a workbook from XML parts with the system `zip`, so each case states exactly what it
/// feeds the reader.
private func makeWorkbook(sheet: String, sharedStrings: String? = nil, styles: String? = nil, date1904: Bool = false, extraSheets: [String: String] = [:]) throws -> URL {
    let root = FileManager.default.temporaryDirectory.appending(path: "lv-xlsx-\(UUID().uuidString)")
    let parts = root.appending(path: "parts")
    func write(_ path: String, _ text: String) throws {
        let url = parts.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }
    let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    try write("_rels/.rels", """
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="\(rel)/officeDocument" Target="xl/workbook.xml"/></Relationships>
    """)
    var sheetEntries = #"<sheet name="Data" sheetId="1" r:id="rId1"/>"#
    var relEntries = #"<Relationship Id="rId1" Type="\#(rel)/worksheet" Target="worksheets/sheet1.xml"/>"#
    for (offset, name) in extraSheets.keys.sorted().enumerated() {
        let id = offset + 2
        sheetEntries += #"<sheet name="\#(name)" sheetId="\#(id)" r:id="rId\#(id)"/>"#
        relEntries += #"<Relationship Id="rId\#(id)" Type="\#(rel)/worksheet" Target="worksheets/sheet\#(id).xml"/>"#
        try write("xl/worksheets/sheet\(id).xml", #"<worksheet xmlns="\#(main)"><sheetData>\#(extraSheets[name]!)</sheetData></worksheet>"#)
    }
    if sharedStrings != nil { relEntries += #"<Relationship Id="rS" Type="\#(rel)/sharedStrings" Target="sharedStrings.xml"/>"# }
    if styles != nil { relEntries += #"<Relationship Id="rT" Type="\#(rel)/styles" Target="styles.xml"/>"# }
    try write("xl/workbook.xml", #"<workbook xmlns="\#(main)" xmlns:r="\#(rel)"><workbookPr date1904="\#(date1904 ? 1 : 0)"/><sheets>\#(sheetEntries)</sheets></workbook>"#)
    try write("xl/_rels/workbook.xml.rels", #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\#(relEntries)</Relationships>"#)
    try write("xl/worksheets/sheet1.xml", #"<worksheet xmlns="\#(main)">\#(sheet)</worksheet>"#)
    if let sharedStrings { try write("xl/sharedStrings.xml", #"<sst xmlns="\#(main)">\#(sharedStrings)</sst>"#) }
    if let styles { try write("xl/styles.xml", #"<styleSheet xmlns="\#(main)">\#(styles)</styleSheet>"#) }

    let output = root.appending(path: "book.xlsx")
    let zip = Process()
    zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
    zip.currentDirectoryURL = parts
    zip.arguments = ["-q", "-r", output.path, "."]
    try zip.run()
    zip.waitUntilExit()
    #expect(zip.terminationStatus == 0)
    return output
}

private func readAll(_ source: SpreadsheetSource, sheet: Int = 0) throws -> (rows: [Int: SheetRow], batches: [SheetBatch]) {
    var batches: [SheetBatch] = []
    try source.readSheet(source.sheets[sheet]) { batches.append($0) }
    var rows: [Int: SheetRow] = [:]
    for batch in batches { for (index, row) in batch.rows { rows[index] = row } }
    return (rows, batches)
}

struct XLSXReaderTests {
    static let enUS = Locale(identifier: "en_US_POSIX")

    @Test func readsSharedInlineNumericBooleanAndSparseCells() throws {
        let url = try makeWorkbook(
            sheet: """
            <dimension ref="A1:D3"/><cols><col min="1" max="1" width="20"/></cols><sheetData>
            <row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="inlineStr"><is><t>İzmir</t></is></c></row>
            <row r="3"><c r="A3"><v>42</v></c><c r="D3" t="b"><v>1</v></c><c r="C3" t="str"><f>A3&amp;"x"</f><v>42x</v></c></row>
            </sheetData>
            """,
            sharedStrings: #"<si><t>Şehir</t><rPh><t>ignored</t></rPh></si>"#
        )
        let reader = try XLSXReader(url: url, locale: Self.enUS)
        #expect(reader.sheets.map(\.name) == ["Data"])
        let (rows, batches) = try readAll(reader)
        #expect(rows[0]?.cell(at: 0)?.text == "Şehir")
        #expect(rows[0]?.cell(at: 1)?.text == "İzmir")
        #expect(rows[1] == nil)
        #expect(rows[2]?.cell(at: 0) == SheetCell(text: "42", isNumeric: true))
        #expect(rows[2]?.cell(at: 1) == nil)
        #expect(rows[2]?.cell(at: 2)?.text == "42x")
        #expect(rows[2]?.cell(at: 3)?.text == "TRUE")
        #expect(batches.first?.declaredRowCount == 3)
        #expect(batches.first?.declaredColumnCount == 4)
        #expect(batches.first?.columnWidths[0] == 150)
    }

    @Test func appliesNumberFormatsDatesAndBoldFromStyles() throws {
        let styles = """
        <numFmts count="2"><numFmt numFmtId="164" formatCode="&quot;₺&quot;#,##0.00"/><numFmt numFmtId="165" formatCode="yyyy-mm-dd"/></numFmts>
        <fonts count="2"><font><sz val="11"/></font><font><b/><sz val="11"/></font></fonts>
        <cellXfs count="5"><xf numFmtId="0" fontId="0"/><xf numFmtId="164" fontId="0"/><xf numFmtId="165" fontId="0"/><xf numFmtId="10" fontId="1"/><xf numFmtId="3" fontId="0"/></cellXfs>
        """
        let url = try makeWorkbook(sheet: """
            <sheetData><row r="1">
            <c r="A1" s="1"><v>1234.5</v></c><c r="B1" s="2"><v>45000</v></c><c r="C1" s="3"><v>0.1234</v></c>
            <c r="D1" s="4"><v>-9876543</v></c><c r="E1"><v>0.1</v></c><c r="F1"><v>1E-3</v></c>
            </row></sheetData>
            """, styles: styles)
        let (rows, _) = try readAll(XLSXReader(url: url, locale: Self.enUS))
        let row = try #require(rows[0])
        #expect(row.cell(at: 0)?.text == "₺1,234.50")
        #expect(row.cell(at: 1)?.isNumeric == true)
        #expect(row.cell(at: 2)?.text == "12.34%")
        #expect(row.cell(at: 2)?.isBold == true)
        #expect(row.cell(at: 3)?.text == "-9,876,543")
        #expect(row.cell(at: 4)?.text == "0.1")
        #expect(row.cell(at: 5)?.text == "0.001")
    }

    @Test(arguments: [(false, "2023-03-15"), (true, "2027-03-16")])
    func datesUseTheWorkbookEpochAndTheirOwnPattern(date1904: Bool, expected: String) throws {
        let styles = #"<numFmts><numFmt numFmtId="165" formatCode="yyyy-mm-dd"/></numFmts><fonts><font/></fonts><cellXfs><xf numFmtId="0"/><xf numFmtId="165"/></cellXfs>"#
        let url = try makeWorkbook(sheet: #"<sheetData><row r="1"><c r="A1" s="1"><v>45000</v></c></row></sheetData>"#, styles: styles, date1904: date1904)
        let (rows, _) = try readAll(XLSXReader(url: url, locale: Self.enUS))
        #expect(rows[0]?.cell(at: 0)?.text == expected)
    }

    @Test(arguments: [
        ("yyyy-mm-dd", "yyyy-MM-dd"), ("dd/mm/yy", "dd/MM/yy"), ("[$-409]d\\-mmm\\-yy;@", "d-MMM-yy"),
        ("h:mm", "H:mm"), ("hh:mm:ss AM/PM", "hh:mm:ss a"), ("mm:ss", "mm:ss"), ("mmmm yyyy", "MMMM yyyy"),
        ("dddd, d \"de\" mmmm", "EEEE, d 'de' MMMM"),
    ])
    func excelDateCodesTranslate(code: String, pattern: String) {
        #expect(CellFormat.dateFormat(fromExcel: code[...]) == pattern)
    }

    @Test(arguments: [
        ("#,##0,", 1_234_567.0, "1,235"), ("#,##0.0,,", 9_876_543.0, "9.9"), ("0.00", -0.001, "0.00"),
        ("0 \"(est.)\"", 12.0, "12 (est.)"), ("_(* #,##0_);_(* (#,##0);_(* \"-\"_)", 1500.0, "1,500"),
    ])
    func numberFormats(code: String, value: Double, expected: String) {
        let format = CellFormat(code: code, locale: Self.enUS)
        #expect(format.format(value, date1904: false, general: CellFormat.generalFormatter(locale: Self.enUS)) == expected)
    }

    @Test func hostileSizesAreClampedNotFatal() throws {
        let url = try makeWorkbook(sheet: """
            <dimension ref="A1:AAAAAAAAAAAAAAAAAAAAAAAAAA9"/><cols><col min="5" max="3" width="10"/><col min="1" max="1" width="9" hidden="true"/></cols>
            <sheetData><row r="1"><c r="AAAAAAAAAAAAAAAAAAAAAAAAAAA1"><v>1</v></c><c r="B1"><v>2</v></c></row>
            <row r="0"><c r="A0"><v>3</v></c></row><row r="2000000000"><c r="A2000000000"><v>4</v></c></row></sheetData>
            """)
        var batches: [SheetBatch] = []
        let reader = try XLSXReader(url: url, locale: Self.enUS)
        try reader.readSheet(reader.sheets[0]) { batches.append($0) }
        let rows = batches.flatMap(\.rows)
        #expect(rows.map(\.index) == [0])
        #expect(rows.first?.row.columns == [0, 1])
        #expect(batches.first?.columnWidths[0] == 0)
    }

    @Test func streamsLargeSheetsInBatchesAndListsEverySheet() throws {
        let body = (1...12_000).map { #"<row r="\#($0)"><c r="A\#($0)"><v>\#($0)</v></c></row>"# }.joined()
        let url = try makeWorkbook(sheet: "<sheetData>\(body)</sheetData>", extraSheets: ["Second": #"<row r="1"><c r="A1" t="inlineStr"><is><t>hi</t></is></c></row>"#])
        let reader = try XLSXReader(url: url, locale: Self.enUS)
        #expect(reader.sheets.map(\.name) == ["Data", "Second"])
        let (rows, batches) = try readAll(reader)
        #expect(rows.count == 12_000)
        #expect(rows[11_999]?.cell(at: 0)?.text == "12000")
        #expect(batches.first?.rows.count == 200)
        #expect(batches.count > 2)
        #expect(try readAll(reader, sheet: 1).rows[0]?.cell(at: 0)?.text == "hi")
    }

    @Test func rejectsFilesThatAreNotWorkbooks() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "not-\(UUID().uuidString).xlsx")
        try Data("plain text".utf8).write(to: url)
        #expect(throws: (any Error).self) { try XLSXReader(url: url) }
        let docx = try makeWorkbook(sheet: "<sheetData/>")
        try FileManager.default.removeItem(at: docx)
        #expect(throws: (any Error).self) { try XLSXReader(url: docx) }
    }

    @Test func readsTheBundledSample() throws {
        let sample = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "samples/sample.xlsx")
        let reader = try XLSXReader(url: sample, locale: Self.enUS)
        let (rows, _) = try readAll(reader)
        #expect(rows[1]?.cell(at: 0)?.text == "Ayşe")
        #expect(rows[1]?.cell(at: 2)?.text == "92")
    }
}

struct CSVReaderTests {
    private func parse(_ text: String, delimiter: UInt8? = nil) -> [Int: SheetRow] {
        var rows: [Int: SheetRow] = [:]
        CSVReader.parse(Array(text.utf8), delimiter: delimiter) { batch in
            for (index, row) in batch.rows { rows[index] = row }
        }
        return rows
    }

    @Test func handlesQuotesEscapesNewlinesAndCRLF() {
        let rows = parse("name,note\r\n\"Doe, Jane\",\"said \"\"hi\"\"\nthen left\"\r\nAli,\r\n")
        #expect(rows[0]?.cell(at: 1)?.text == "note")
        #expect(rows[1]?.cell(at: 0)?.text == "Doe, Jane")
        #expect(rows[1]?.cell(at: 1)?.text == "said \"hi\"\nthen left")
        #expect(rows[2]?.cell(at: 0)?.text == "Ali")
        #expect(rows[2]?.cell(at: 1) == nil)
        #expect(rows.count == 3)
    }

    @Test func detectsSemicolonsAndTabs() {
        #expect(parse("a;b;c\n1,5;2,5;3\n")[1]?.cell(at: 1)?.text == "2,5")
        #expect(parse("a\tb\n1\t2\n")[1]?.cell(at: 1)?.text == "2")
        #expect(parse("a,b\n1,2\n", delimiter: UInt8(ascii: "\t"))[1]?.cell(at: 0)?.text == "1,2")
    }

    @Test func marksNumbersForRightAlignment() {
        let row = parse("12,-3.5,1e3,abc,12abc\n")[0]
        #expect(row?.cells.map(\.isNumeric) == [true, true, true, false, false])
    }

    @Test func emptyFileStillDeliversOneBatch() {
        var count = 0
        CSVReader.parse([], delimiter: nil) { _ in count += 1 }
        #expect(count == 1)
    }

    @Test func readsTheBundledSampleWithItsName() throws {
        let sample = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "samples/sample.csv")
        let reader = CSVReader(url: sample)
        #expect(reader.sheets.map(\.name) == ["sample"])
        var rows: [Int: SheetRow] = [:]
        try reader.readSheet(reader.sheets[0]) { for (index, row) in $0.rows { rows[index] = row } }
        #expect(rows[2]?.cell(at: 1)?.text == "Ankara")
    }
}

struct SheetHelpersTests {
    @Test func columnNamesRoundTrip() {
        for index in [0, 25, 26, 27, 701, 702, 16_383] {
            #expect(columnIndex(letters: columnName(index)) == index)
        }
        #expect(columnName(27) == "AB")
        #expect(cellReference("B12")! == (11, 1))
        #expect(cellReference("12") == nil)
    }

    @Test func rowsKeepColumnsSortedWhenCellsArriveOutOfOrder() {
        var row = SheetRow()
        row.set(SheetCell(text: "c"), at: 5)
        row.set(SheetCell(text: "a"), at: 1)
        row.set(SheetCell(text: "b"), at: 3)
        row.set(SheetCell(text: "B"), at: 3)
        #expect(row.columns == [1, 3, 5])
        #expect(row.cell(at: 3)?.text == "B")
        #expect(row.cell(at: 4) == nil)
    }
}
