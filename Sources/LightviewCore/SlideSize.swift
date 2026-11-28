import Foundation

public enum SlideSize {
    /// Width over height of a PowerPoint (OOXML) deck's slides, from `<p:sldSz cx="…" cy="…"/>`.
    /// Nil when the file is not a readable deck or the size is missing or implausible.
    public static func aspectRatio(of url: URL) -> Double? {
        guard let zip = try? ZipArchive(url: url),
              let xml = try? zip.read("ppt/presentation.xml") else { return nil }
        return aspectRatio(presentationXML: String(decoding: xml.prefix(65_536), as: UTF8.self))
    }

    static func aspectRatio(presentationXML xml: String) -> Double? {
        guard let tag = xml.firstMatch(of: /<p:sldSz\b[^>]*>/)?.output else { return nil }
        func attribute(_ name: String) -> Double? {
            guard let range = tag.range(of: " \(name)=\"") else { return nil }
            let value = tag[range.upperBound...].prefix { $0 != "\"" }
            return Double(value)
        }
        guard let width = attribute("cx"), let height = attribute("cy"), width > 0, height > 0 else { return nil }
        let ratio = width / height
        return (0.2...5).contains(ratio) ? ratio : nil
    }
}
