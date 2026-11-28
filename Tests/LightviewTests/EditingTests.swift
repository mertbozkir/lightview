import AppKit
import LightviewCore
import Testing
@testable import Lightview

/// Edits go through the real document, window and text view, then save to disk with AppKit's save
/// path, and the file is read back.
@MainActor
struct EditingTests {
    private func copyOfSample(_ name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "lightview-edit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appending(path: name)
        try FileManager.default.copyItem(at: RenderSmokeTests.samples.appending(path: name), to: url)
        return url
    }

    private func open(_ url: URL) throws -> (ViewerDocument, NSWindow) {
        let document = try ViewerDocument(contentsOf: url, ofType: "public.plain-text")
        document.makeWindowControllers()
        let window = try #require(document.windowControllers.first?.window)
        window.setFrame(NSRect(x: -10_000, y: 0, width: 900, height: 700), display: false)
        window.contentView?.layoutSubtreeIfNeeded()
        return (document, window)
    }

    /// AppKit closes the undo group, and so counts the change, at the end of a run-loop turn.
    private func settle() {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    }

    private func save(_ document: ViewerDocument, to url: URL) async throws {
        try await document.save(to: url, ofType: "public.plain-text", for: .saveOperation)
    }

    @Test func typingInPlainTextMarksEditedAndSaves() async throws {
        let url = try copyOfSample("sample.txt")
        let original = try String(contentsOf: url, encoding: .utf8)
        let (document, window) = try open(url)
        defer { window.close() }
        let textView = try #require((window.contentViewController as? TextViewController)?.textView)
        #expect(textView.isEditable)
        #expect(textView.undoManager === document.undoManager)

        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.insertText("Düzenlendi. ", replacementRange: textView.selectedRange())
        settle()
        #expect(document.isDocumentEdited)
        let saveItem = NSMenuItem(title: "Save", action: #selector(NSDocument.save(_:)), keyEquivalent: "s")
        #expect(document.validateUserInterfaceItem(saveItem))

        try await save(document, to: url)
        #expect(try String(contentsOf: url, encoding: .utf8) == "Düzenlendi. " + original)
    }

    @Test func undoRevertsTheEdit() throws {
        let url = try copyOfSample("sample.txt")
        let (document, window) = try open(url)
        defer { window.close() }
        let textView = try #require((window.contentViewController as? TextViewController)?.textView)
        let before = textView.string
        textView.insertText("x", replacementRange: NSRange(location: 0, length: 0))
        settle()
        #expect(document.isDocumentEdited)
        document.undoManager?.undo()
        settle()
        #expect(textView.string == before)
        #expect(!document.isDocumentEdited)
    }

    @Test func markdownSourceEditShowsInPreviewAndSaves() async throws {
        let url = try copyOfSample("sample.md")
        let (document, window) = try open(url)
        defer { window.close() }
        let markdown = try #require(window.contentViewController as? MarkdownViewController)
        #expect(!markdown.isShowingSource)

        markdown.toggleMarkdownSource(nil)
        let editor = try #require(markdown.printableView)
        #expect(editor.isEditable)
        editor.insertText("# Yeni başlık\n\n", replacementRange: NSRange(location: 0, length: 0))
        settle()
        #expect(document.isDocumentEdited)

        markdown.toggleMarkdownSource(nil)
        let preview = try #require(markdown.printableView)
        #expect(!preview.isEditable)
        #expect(preview.string.hasPrefix("Yeni başlık\n"))

        try await save(document, to: url)
        #expect(try String(contentsOf: url, encoding: .utf8).hasPrefix("# Yeni başlık\n\n"))
    }

    @Test func rtfStaysReadOnly() throws {
        let document = ViewerDocument()
        try document.read(from: RenderSmokeTests.samples.appending(path: "sample.rtf"), ofType: "")
        document.makeWindowControllers()
        let window = try #require(document.windowControllers.first?.window)
        defer { window.close() }
        let textView = try #require((window.contentViewController as? TextViewController)?.textView)
        #expect(!textView.isEditable)
        #expect(throws: (any Error).self) { try document.data(ofType: "public.rtf") }
        let save = NSMenuItem(title: "Save", action: #selector(NSDocument.save(_:)), keyEquivalent: "s")
        #expect(!document.validateUserInterfaceItem(save))
    }
}
