import Foundation
import UniformTypeIdentifiers

/// Which viewer renders a file.
public enum ContentKind: String, Sendable, CaseIterable {
    case pdf
    case markdown
    case richText
    case plainText
    /// XLSX, CSV and TSV, drawn by Lightview's own grid. Other workbook formats use Quick Look.
    case spreadsheet
    /// Office, iWork, CSV, images and anything else the system Quick Look renderer understands.
    case quickLook

    static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd", "mkdn"]
    static let spreadsheetExtensions: Set<String> = ["xlsx", "xlsm", "csv", "tsv"]

    public static func detect(url: URL) -> ContentKind {
        let declared = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType
        let type = declared ?? UTType(filenameExtension: url.pathExtension)
        let kind = detect(type: type, pathExtension: url.pathExtension)
        // Extensionless files (Makefile, LICENSE, .env) come back as generic data or a dynamic
        // type; sniff them instead of handing a text file to Quick Look.
        let isGeneric = type.map { $0.isDynamic || $0 == .data } ?? true
        if kind == .quickLook, isGeneric, Self.sniffText(url: url) {
            return .plainText
        }
        return kind
    }

    public static func detect(type: UTType?, pathExtension: String) -> ContentKind {
        if markdownExtensions.contains(pathExtension.lowercased()) { return .markdown }
        if spreadsheetExtensions.contains(pathExtension.lowercased()) { return .spreadsheet }
        guard let type else { return .quickLook }
        if type.conforms(to: .pdf) { return .pdf }
        if let markdown = UTType("net.daringfireball.markdown"), type.conforms(to: markdown) { return .markdown }
        if type.conforms(to: .rtf) || type.conforms(to: .rtfd) || type.conforms(to: .flatRTFD) { return .richText }
        if type.conforms(to: .commaSeparatedText) || type.conforms(to: .tabSeparatedText) { return .spreadsheet }
        // Quick Look draws HTML through WebKit and SVG as an image, both better than raw text.
        if type.conforms(to: .html) || type.conforms(to: .image) { return .quickLook }
        if type.conforms(to: .text) { return .plainText }
        return .quickLook
    }

    static func sniffText(url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let prefix = try? handle.read(upToCount: 8192) else { return false }
        return TextDecoding.looksLikeText(prefix)
    }
}
