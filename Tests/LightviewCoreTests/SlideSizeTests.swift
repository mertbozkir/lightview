import Foundation
import Testing
@testable import LightviewCore

struct SlideSizeTests {
    @Test(arguments: [
        (#"<p:sldSz cx="12192000" cy="6858000"/>"#, 16.0 / 9),
        (#"<p:sldSz cy="5143500" cx="9144000"/>"#, 16.0 / 9),
        (#"<p:sldSz cx="9144000" cy="6858000" type="screen4x3"/>"#, 4.0 / 3),
    ])
    func readsTheSlideSize(xml: String, expected: Double) throws {
        let ratio = try #require(SlideSize.aspectRatio(presentationXML: "<p:presentation>\(xml)</p:presentation>"))
        #expect(abs(ratio - expected) < 0.001)
    }

    @Test(arguments: [
        "<p:presentation/>",
        #"<p:sldSz cx="0" cy="6858000"/>"#,
        #"<p:sldSz cx="9144000"/>"#,
        #"<p:sldSz cx="99999999999" cy="1"/>"#,
        #"<p:sldSzX cx="9144000" cy="6858000"/>"#,
    ])
    func rejectsMissingOrImplausibleSizes(xml: String) {
        #expect(SlideSize.aspectRatio(presentationXML: xml) == nil)
    }

    @Test func readsTheBundledDeck() throws {
        let samples = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "samples")
        let ratio = try #require(SlideSize.aspectRatio(of: samples.appending(path: "sample.pptx")))
        #expect(abs(ratio - 4.0 / 3) < 0.001)
        #expect(SlideSize.aspectRatio(of: samples.appending(path: "sample.docx")) == nil)
        #expect(SlideSize.aspectRatio(of: samples.appending(path: "sample.pdf")) == nil)
    }
}
