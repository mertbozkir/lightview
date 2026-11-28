import PDFKit
import Testing
@testable import Lightview

@MainActor
struct PDFSearchTests {
    @Test @MainActor func largePDFStartsWithThumbnailsOnDemand() throws {
        let document = PDFDocument()
        for index in 0..<200 {
            document.insert(PDFPage(), at: index)
        }
        let controller = PDFViewController(document: document)
        _ = controller.view

        let sidebar = try #require(controller.splitViewItems.first)
        let thumbnails = try #require(sidebar.viewController.view.subviews.first as? PDFThumbnailView)
        #expect(sidebar.isCollapsed)
        #expect(thumbnails.pdfView == nil)

        sidebar.isCollapsed = false
        #expect(thumbnails.pdfView === controller.pdfView)
    }

    @Test func searchFindsEveryMatchAndStepsThroughPages() throws {
        let url = RenderSmokeTests.samples.appending(path: "sample.pdf")
        let document = try #require(PDFDocument(url: url))
        let controller = PDFViewController(document: document)
        _ = controller.view

        controller.search("NEEDLE")
        let deadline = Date(timeIntervalSinceNow: 5)
        while controller.matches.count < 5, Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
        #expect(controller.matches.count == 5)
        #expect(controller.pdfView.currentSelection?.pages.first == document.page(at: 0))

        controller.step(by: 1)
        #expect(controller.pdfView.currentSelection?.pages.first == document.page(at: 1))
        controller.step(by: -2)
        #expect(controller.pdfView.currentSelection?.pages.first == document.page(at: 4))
    }
}
