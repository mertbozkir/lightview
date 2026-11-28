import AppKit
import Testing
@testable import LightviewCore

@MainActor
struct MarkdownRendererTests {
    private func render(_ markdown: String) -> NSAttributedString {
        MarkdownRenderer.render(markdown, baseFontSize: 14)
    }

    private func font(in text: NSAttributedString, of substring: String) -> NSFont? {
        let range = (text.string as NSString).range(of: substring)
        guard range.location != NSNotFound else { return nil }
        return text.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont
    }

    @Test func blocksAreSeparatedByParagraphs() {
        #expect(render("# Title\n\nBody text").string == "Title\nBody text")
    }

    @Test func headingIsLargerAndBold() throws {
        let text = render("# Title\n\nBody")
        let heading = try #require(font(in: text, of: "Title"))
        let body = try #require(font(in: text, of: "Body"))
        #expect(heading.pointSize > body.pointSize)
        #expect(heading.fontDescriptor.symbolicTraits.contains(.bold))
    }

    @Test func inlineStyles() throws {
        let text = render("plain *it* **bold** `code` ~~gone~~")
        #expect(try #require(font(in: text, of: "it")).fontDescriptor.symbolicTraits.contains(.italic))
        #expect(try #require(font(in: text, of: "bold")).fontDescriptor.symbolicTraits.contains(.bold))
        #expect(try #require(font(in: text, of: "code")).fontDescriptor.symbolicTraits.contains(.monoSpace))
        let gone = (text.string as NSString).range(of: "gone")
        #expect(text.attribute(.strikethroughStyle, at: gone.location, effectiveRange: nil) != nil)
    }

    @Test func listsGetMarkersOncePerItem() {
        let text = render("- a\n- b\n\n1. one\n2. two").string
        #expect(text == "•\ta\n•\tb\n1.\tone\n2.\ttwo")
    }

    @Test func hardBreakStaysInParagraph() {
        #expect(render("line one  \nline two").string == "line one\u{2028}line two")
    }

    @Test func linksAreClickable() {
        let text = render("[site](https://example.com)")
        #expect(text.attribute(.link, at: 0, effectiveRange: nil) as? URL == URL(string: "https://example.com"))
    }

    @Test func codeBlockIsMonospacedWithoutTrailingNewline() throws {
        let text = render("```\nlet x = 1\n```\n\nafter")
        #expect(text.string == "let x = 1\nafter")
        #expect(try #require(font(in: text, of: "let x")).fontDescriptor.symbolicTraits.contains(.monoSpace))
    }

    @Test func tablesBecomeTextTables() throws {
        let text = render("| h1 | h2 |\n|----|----|\n| c1 | c2 |")
        #expect(text.string == "h1\nh2\nc1\nc2")
        let location = (text.string as NSString).range(of: "c2").location
        let style = try #require(text.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle)
        let block = try #require(style.textBlocks.first as? NSTextTableBlock)
        #expect(block.startingRow == 1)
        #expect(block.startingColumn == 1)
        #expect(block.table.numberOfColumns == 2)
    }
}
