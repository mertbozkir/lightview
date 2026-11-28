import AppKit
import PDFKit

/// A file decoded into what its viewer needs.
public enum LoadedContent {
    case pdf(PDFDocument)
    case richText(NSAttributedString)
    case plainText(String)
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
            let text = TextDecoding.decode(try Data(contentsOf: url, options: .mappedIfSafe))
            return .richText(MarkdownRenderer.render(text))
        case .richText:
            return .richText(try NSAttributedString(url: url, options: [:], documentAttributes: nil))
        case .plainText:
            return .plainText(TextDecoding.decode(try Data(contentsOf: url, options: .mappedIfSafe)))
        case .quickLook:
            return .quickLook(url)
        }
    }
}
