import AppKit
import LightviewCore
import Testing
@testable import Lightview

@MainActor
struct SheetViewTests {
    static let samples = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "samples")

    private func open(_ url: URL) async throws -> (SheetViewController, NSWindow, ViewerDocument) {
        let document = ViewerDocument()
        try document.read(from: url, ofType: "")
        document.makeWindowControllers()
        let window = try #require(document.windowControllers.first?.window)
        window.setFrame(NSRect(x: -10_000, y: 0, width: 1000, height: 700), display: false)
        let sheet = try #require(window.contentViewController as? SheetViewController)
        window.contentView?.layoutSubtreeIfNeeded()
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline, sheet.loadState == .opening || sheet.loadState == .loading {
            try await Task.sleep(for: .milliseconds(10))
        }
        return (sheet, window, document)
    }

    @Test(arguments: [("sample.xlsx", "Ayşe"), ("sample.csv", "Ayşe")])
    func sampleLoadsIntoTheGrid(name: String, firstName: String) async throws {
        let (sheet, window, document) = try await open(Self.samples.appending(path: name))
        defer { window.close(); withExtendedLifetime(document) {} }
        #expect(sheet.loadState == .loaded)
        #expect(sheet.text(row: 1, column: 0) == firstName)
        #expect(sheet.rowCount == 4)
        #expect(sheet.firstRowsAfter != nil)
    }

    @Test func workbookWithSeveralSheetsSwitchesSheets() async throws {
        let (sheet, window, document) = try await open(Self.samples.appending(path: "sample.xlsx"))
        defer { window.close(); withExtendedLifetime(document) {} }
        try #require(sheet.sheetNames.count == 2)
        sheet.load(sheet: 1)
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline, sheet.loadState == .loading { try await Task.sleep(for: .milliseconds(10)) }
        #expect(sheet.loadState == .loaded)
        #expect(sheet.selectedSheet == 1)
        #expect(sheet.text(row: 1, column: 0) != "Ayşe")
    }

    @Test func windowShrinksToASmallSheet() async throws {
        let (sheet, window, document) = try await open(Self.samples.appending(path: "sample.csv"))
        defer { window.close(); withExtendedLifetime(document) {} }
        let content = window.contentLayoutRect.size
        #expect(content.width < 1000 && content.width >= 480)
        #expect(content.height < 400 && content.height >= 260)
        #expect(sheet.rowCount == 4)
    }

    @Test func windowKeepsItsSizeForALargeSheet() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "tall-\(UUID().uuidString).csv")
        let rows = (1...300).map { "row \($0),\($0 * 2),\($0 * 3),\($0 * 4),\($0 * 5),\($0 * 6),\($0 * 7),\($0 * 8),\($0 * 9),\($0 * 10),\($0 * 11)" }
        try Data(rows.joined(separator: "\n").utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let (_, window, document) = try await open(url)
        defer { window.close(); withExtendedLifetime(document) {} }
        let content = window.contentLayoutRect.size
        #expect(content.height > 600)
    }

    @Test func brokenWorkbookFallsBackToQuickLook() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "broken-\(UUID().uuidString).xlsx")
        try Data("not a zip".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let (sheet, window, document) = try await open(url)
        defer { window.close(); withExtendedLifetime(document) {} }
        #expect(sheet.loadState == .fallback)
    }

    @Test func spreadsheetsOpenLandscapeAndCannotPrint() async throws {
        let (_, window, document) = try await open(Self.samples.appending(path: "sample.csv"))
        defer { window.close(); withExtendedLifetime(document) {} }
        let item = NSMenuItem(title: "Print", action: #selector(NSDocument.printDocument(_:)), keyEquivalent: "")
        #expect(!document.validateUserInterfaceItem(item))
    }
}
