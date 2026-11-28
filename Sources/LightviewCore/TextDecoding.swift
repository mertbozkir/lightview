import Foundation

public enum TextDecoding {
    /// Decodes file bytes for display. Never fails: undecodable bytes become U+FFFD so the user
    /// still sees the file.
    public static func decode(_ data: Data) -> String {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            return String(decoding: data.dropFirst(3), as: UTF8.self)
        }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]),
           let text = String(data: data, encoding: .utf16) {
            return text
        }
        if let text = String(data: data, encoding: .utf8) {
            return text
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
            return converted as String
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Binary files almost always contain NUL bytes in their first few kilobytes; text files never do
    /// (UTF-16 is caught by its BOM before this check matters).
    public static func looksLikeText(_ prefix: Data) -> Bool {
        if prefix.starts(with: [0xFF, 0xFE]) || prefix.starts(with: [0xFE, 0xFF]) { return true }
        return !prefix.contains(0)
    }
}
