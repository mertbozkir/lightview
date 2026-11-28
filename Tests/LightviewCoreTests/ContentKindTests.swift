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
        ("csv", .spreadsheet), ("tsv", .spreadsheet), ("xlsx", .spreadsheet), ("xlsm", .spreadsheet), ("XLSX", .spreadsheet),
        ("docx", .quickLook), ("doc", .quickLook), ("xls", .quickLook), ("numbers", .quickLook), ("ods", .quickLook),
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

struct TextEncodingRoundTripTests {
    private static let cp1254 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.windowsLatin5.rawValue)))

    @Test(arguments: [
        Data("plain ascii\r\nwindows line\n".utf8),
        Data([0xEF, 0xBB, 0xBF]) + Data("BOM şeker".utf8),
        Data([0xFF, 0xFE]) + "Ağaç LE".data(using: .utf16LittleEndian)!,
        Data([0xFE, 0xFF]) + "Ağaç BE".data(using: .utf16BigEndian)!,
        "Işık ğüşöç İstanbul".data(using: cp1254)!,
    ])
    func unchangedTextWritesBackIdenticalBytes(original: Data) {
        #expect(TextDecoding.decodeDetectingEncoding(original).encoded() == original)
    }

    @Test func editKeepsLegacyEncoding() {
        var decoded = TextDecoding.decodeDetectingEncoding("Işık".data(using: Self.cp1254)!)
        decoded.text += " ve ağaç"
        #expect(decoded.encoded() == "Işık ve ağaç".data(using: Self.cp1254)!)
    }

    @Test func characterOutsideLegacyEncodingFallsBackToUTF8() {
        var decoded = TextDecoding.decodeDetectingEncoding("Işık".data(using: Self.cp1254)!)
        decoded.text += " 🚀"
        #expect(decoded.encoded() == Data("Işık 🚀".utf8))
    }
}
