import AppKit
import PDFKit

/// A file decoded into what its viewer needs.
public enum LoadedContent {
    case pdf(PDFDocument)
    case markdown(DecodedText)
    case richText(NSAttributedString)
    case plainText(DecodedText)
    /// Parsed lazily by the grid so the window shows before a large workbook is read.
    case spreadsheet(URL)
    case quickLook(URL)
}

public enum ContentLoaderError: LocalizedError {
    case unreadablePDF(URL)

    public var errorDescription: String? {
        switch self {
        case .unreadablePDF(let url): "“\(url.lastPathComponent)” is not a readable PDF."
        }
    }
}

public enum ContentLoader {
    public static func load(url: URL, kind: ContentKind? = nil) throws -> LoadedContent {
        switch kind ?? ContentKind.detect(url: url) {
        case .pdf:
            guard let document = PDFDocument(url: url) else { throw ContentLoaderError.unreadablePDF(url) }
            return .pdf(document)
        case .markdown:
            return .markdown(TextDecoding.decodeDetectingEncoding(try Data(contentsOf: url, options: .mappedIfSafe)))
        case .richText:
            return .richText(try NSAttributedString(url: url, options: [:], documentAttributes: nil))
        case .plainText:
            return .plainText(TextDecoding.decodeDetectingEncoding(try Data(contentsOf: url, options: .mappedIfSafe)))
        case .spreadsheet:
            return .spreadsheet(url)
        case .quickLook:
            return .quickLook(url)
        }
    }
}
