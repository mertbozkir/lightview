import PDFKit
import Testing
@testable import Lightview

@MainActor
struct PDFSearchTests {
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
