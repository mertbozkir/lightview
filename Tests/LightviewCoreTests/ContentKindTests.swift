import Foundation
import Testing
import UniformTypeIdentifiers
@testable import LightviewCore

struct ContentKindTests {
    @Test(arguments: [
        ("pdf", ContentKind.pdf),
        ("md", .markdown), ("markdown", .markdown), ("MD", .markdown),
        ("rtf", .richText),
        ("txt", .plainText), ("json", .plainText), ("swift", .plainText), ("py", .plainText),
        ("yaml", .plainText), ("xml", .plainText), ("log", .plainText),
        ("csv", .quickLook), ("tsv", .quickLook),
        ("docx", .quickLook), ("doc", .quickLook), ("xlsx", .quickLook), ("xls", .quickLook),
        ("pptx", .quickLook), ("ppt", .quickLook), ("key", .quickLook),
        ("html", .quickLook), ("svg", .quickLook), ("png", .quickLook),
    ])
    func extensionMapsToViewer(ext: String, expected: ContentKind) {
        #expect(ContentKind.detect(type: UTType(filenameExtension: ext), pathExtension: ext) == expected)
    }

    @Test func extensionlessTextFileIsSniffedAsText() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "Makefile-\(UUID().uuidString)")
        try Data("all:\n\techo hi\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(ContentKind.detect(url: url) == .plainText)
    }

    @Test func extensionlessBinaryFileGoesToQuickLook() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "blob-\(UUID().uuidString)")
        try Data([0x7F, 0x45, 0x4C, 0x46, 0x00, 0x01]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(ContentKind.detect(url: url) == .quickLook)
    }
}

struct TextDecodingTests {
    @Test func utf8WithBOMDropsBOM() {
        #expect(TextDecoding.decode(Data([0xEF, 0xBB, 0xBF]) + Data("şeker".utf8)) == "şeker")
    }

    @Test func utf16WithBOM() {
        let data = "Ağaç".data(using: .utf16)!
        #expect(TextDecoding.decode(data) == "Ağaç")
    }

    @Test func turkishWindows1254FallsBack() {
        let cp1254 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.windowsLatin5.rawValue)))
        let data = "Işık ğüşöç İstanbul".data(using: cp1254)!
        #expect(String(data: data, encoding: .utf8) == nil)
        #expect(TextDecoding.decode(data).contains("stanbul"))
    }

    @Test func binaryDetection() {
        #expect(TextDecoding.looksLikeText(Data("hello".utf8)))
        #expect(!TextDecoding.looksLikeText(Data([0x50, 0x4B, 0x03, 0x04, 0x00])))
    }
}
