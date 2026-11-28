import Foundation

/// A text file's contents plus how its bytes were encoded, so an edited file can be written back
/// the way it was read.
public struct DecodedText: Sendable, Equatable {
    public var text: String
    public let encoding: String.Encoding
    public let hasByteOrderMark: Bool

    public init(text: String, encoding: String.Encoding, hasByteOrderMark: Bool = false) {
        self.text = text
        self.encoding = encoding
        self.hasByteOrderMark = hasByteOrderMark
    }

    /// Bytes in the original encoding, or UTF-8 when an edit added characters that encoding cannot
    /// hold (for example an emoji in a cp1254 file).
    public func encoded() -> Data {
        if let body = text.data(using: encoding, allowLossyConversion: false) {
            return (hasByteOrderMark ? Self.byteOrderMark(for: encoding) : Data()) + body
        }
        return Data(text.utf8)
    }

    private static func byteOrderMark(for encoding: String.Encoding) -> Data {
        switch encoding {
        case .utf8: Data([0xEF, 0xBB, 0xBF])
        case .utf16LittleEndian: Data([0xFF, 0xFE])
        case .utf16BigEndian: Data([0xFE, 0xFF])
        default: Data()
        }
    }
}

public enum TextDecoding {
    /// Decodes file bytes for display. Never fails: undecodable bytes become U+FFFD so the user
    /// still sees the file.
    public static func decode(_ data: Data) -> String {
        decodeDetectingEncoding(data).text
    }

    public static func decodeDetectingEncoding(_ data: Data) -> DecodedText {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            return DecodedText(text: String(decoding: data.dropFirst(3), as: UTF8.self), encoding: .utf8, hasByteOrderMark: true)
        }
        for (bom, encoding) in [([UInt8]([0xFF, 0xFE]), String.Encoding.utf16LittleEndian), ([0xFE, 0xFF], .utf16BigEndian)]
        where data.starts(with: bom) {
            if let text = String(data: data.dropFirst(2), encoding: encoding) {
                return DecodedText(text: text, encoding: encoding, hasByteOrderMark: true)
            }
        }
        if let text = String(data: data, encoding: .utf8) {
            return DecodedText(text: text, encoding: .utf8)
        }
        var converted: NSString?
        var lossy: ObjCBool = false
        let turkish = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.windowsLatin5.rawValue))
        let suggested = [turkish, String.Encoding.windowsCP1252.rawValue].map { NSNumber(value: $0) }
        let encoding = NSString.stringEncoding(
            for: data,
            encodingOptions: [.suggestedEncodingsKey: suggested, .allowLossyKey: false],
            convertedString: &converted,
            usedLossyConversion: &lossy
        )
        if encoding != 0, let converted {
            return DecodedText(text: converted as String, encoding: String.Encoding(rawValue: encoding))
        }
        return DecodedText(text: String(decoding: data, as: UTF8.self), encoding: .utf8)
    }

    /// Binary files almost always contain NUL bytes in their first few kilobytes; text files never do
    /// (UTF-16 is caught by its BOM before this check matters).
    public static func looksLikeText(_ prefix: Data) -> Bool {
        if prefix.starts(with: [0xFF, 0xFE]) || prefix.starts(with: [0xFE, 0xFF]) { return true }
        return !prefix.contains(0)
    }
}
