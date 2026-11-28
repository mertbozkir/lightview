import AppKit
import LightviewCore
import Testing
@testable import Lightview

/// Tabs share one window frame, so switching to a tab re-applies that document's shape.
@MainActor
struct WindowLayoutTests {
    private func controller(_ name: String) throws -> ViewerWindowController {
        let content = try ContentLoader.load(url: RenderSmokeTests.samples.appending(path: name))
        return ViewerWindowController(content: content)
    }

    @Test(arguments: [("sample.pptx", true), ("sample.xlsx", true), ("sample.docx", false), ("sample.pdf", false)])
    func opensInTheDocumentsShape(name: String, landscape: Bool) throws {
        let size = try #require(try controller(name).window?.frame.size)
        #expect((size.width > size.height) == landscape)
    }

    @Test func switchingToASlideTabMakesTheWindowLandscape() throws {
        let slides = try controller("sample.pptx")
        let window = try #require(slides.window)
        window.setFrame(NSRect(x: 0, y: 0, width: 700, height: 900), display: false)
        slides.applyPreferredLayout()
        #expect(window.frame.width > window.frame.height)
        window.close()
    }

    @Test func textKeepsTheUsersSize() throws {
        let text = try controller("sample.txt")
        let window = try #require(text.window)
        let frame = NSRect(x: 0, y: 0, width: 1300, height: 500)
        window.setFrame(frame, display: false)
        text.applyPreferredLayout()
        #expect(window.frame == frame)
        window.close()
    }
}
