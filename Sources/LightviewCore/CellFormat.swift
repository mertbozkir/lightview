import Foundation

/// The parts of an Excel number format that matter for reading a sheet: decimals, grouping,
/// percent, dates and literal text such as a currency sign. Anything else shows as General.
/// Formatters are built once per style, not per cell.
struct CellFormat: @unchecked Sendable {
    private enum Kind {
        case general
        case number(NumberFormatter, prefix: String, suffix: String, scale: Double)
        case date(DateFormatter)
        case text
    }

    private let kind: Kind

    static let general = CellFormat(kind: .general)

    private init(kind: Kind) { self.kind = kind }

    /// Formats built into Excel that files reference by id without spelling them out.
    static func builtIn(_ id: Int, locale: Locale) -> CellFormat {
        switch id {
        case 1: CellFormat(code: "0", locale: locale)
        case 2: CellFormat(code: "0.00", locale: locale)
        case 3: CellFormat(code: "#,##0", locale: locale)
        case 4: CellFormat(code: "#,##0.00", locale: locale)
        case 9: CellFormat(code: "0%", locale: locale)
        case 10: CellFormat(code: "0.00%", locale: locale)
        case 11: CellFormat(code: "0.00E+00", locale: locale)
        // These follow the reader's locale in Excel too, so they use the system's short styles.
        case 14...17, 27...36, 50...58: CellFormat(kind: .date(localeFormatter(date: .short, time: .none, locale: locale)))
        case 22: CellFormat(kind: .date(localeFormatter(date: .short, time: .short, locale: locale)))
        case 18...21, 45...47: CellFormat(kind: .date(localeFormatter(date: .none, time: .short, locale: locale)))
        case 37...40: CellFormat(code: "#,##0.00", locale: locale)
        case 49: CellFormat(kind: .text)
        default: .general
        }
    }

    init(code: String, locale: Locale) {
        // Positive section only; a negative number keeps its minus sign.
        let section = Self.firstSection(of: code)
        var literalPrefix = ""
        var literalSuffix = ""
        var pattern = ""
        var seenDigit = false
        var index = section.startIndex
        while index < section.endIndex {
            let character = section[index]
            switch character {
            case "\"":
                let close = section[section.index(after: index)...].firstIndex(of: "\"") ?? section.endIndex
                let literal = String(section[section.index(after: index)..<close])
                if seenDigit { literalSuffix += literal } else { literalPrefix += literal }
                index = close < section.endIndex ? section.index(after: close) : close
                continue
            case "[":
                // [Red], [$-41F] and [$€-407]: keep only a currency symbol.
                let close = section[index...].firstIndex(of: "]") ?? section.endIndex
                let inner = section[section.index(after: index)..<close]
                if inner.hasPrefix("$") {
                    let symbol = inner.dropFirst().prefix { $0 != "-" }
                    if seenDigit { literalSuffix += symbol } else { literalPrefix += symbol }
                }
                index = close < section.endIndex ? section.index(after: close) : close
                continue
            case "\\":
                let next = section.index(after: index)
                if next < section.endIndex {
                    if seenDigit { literalSuffix.append(section[next]) } else { literalPrefix.append(section[next]) }
                    index = section.index(after: next)
                    continue
                }
            case "_", "*":
                // Padding instructions: skip the character they apply to.
                index = section.index(index, offsetBy: 2, limitedBy: section.endIndex) ?? section.endIndex
                continue
            case "0", "#", "?", ".", ",", "%", "E", "e", "+":
                seenDigit = seenDigit || "0#?".contains(character)
                pattern.append(character)
            case "$", "€", "£", "¥", "₺", "-", "(", ")", " ":
                if seenDigit { literalSuffix.append(character) } else { literalPrefix.append(character) }
            default:
                pattern.append(character)
            }
            index = section.index(after: index)
        }

        let lower = pattern.lowercased()
        if section.uppercased() == "GENERAL" || (pattern.isEmpty && literalPrefix.isEmpty && literalSuffix.isEmpty) {
            kind = .general
        } else if section == "@" {
            kind = .text
        } else if lower.contains("y") || lower.contains("d") || lower.contains("h") || (lower.contains("m") && !seenDigit) {
            kind = .date(Self.dateFormatter(code: section, locale: locale))
        } else {
            let formatter = NumberFormatter()
            formatter.locale = locale
            let percent = pattern.contains("%")
            formatter.numberStyle = pattern.contains("E") || pattern.contains("e") ? .scientific : (percent ? .percent : .decimal)
            let decimals = pattern.split(separator: ".", maxSplits: 1).dropFirst().first?
                .prefix { "0#?".contains($0) }.count ?? 0
            formatter.minimumFractionDigits = decimals
            formatter.maximumFractionDigits = decimals
            // Commas after the last digit divide by a thousand each: #,##0, shows 1234567 as 1,235.
            let lastDigit = pattern.lastIndex { "0#?".contains($0) } ?? pattern.endIndex
            let scaleCommas = lastDigit < pattern.endIndex ? pattern[pattern.index(after: lastDigit)...].prefix { $0 == "," }.count : 0
            let integer = pattern[..<lastDigit].split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
            formatter.usesGroupingSeparator = integer.contains(",")
            if percent { formatter.multiplier = 100 }
            kind = .number(formatter, prefix: literalPrefix, suffix: literalSuffix, scale: pow(1000, Double(scaleCommas)))
        }
    }

    var isDate: Bool {
        if case .date = kind { return true }
        return false
    }

    func format(_ value: Double, date1904: Bool, general: NumberFormatter) -> String {
        switch kind {
        case .general, .text:
            return Self.general(value, formatter: general)
        case .number(let formatter, let prefix, let suffix, let scale):
            guard let body = formatter.string(from: NSNumber(value: abs(value) / scale)) else { return Self.general(value, formatter: general) }
            // A value that rounds to zero shows as 0.00, not -0.00.
            let negative = value < 0 && body.contains { ("1"..."9").contains($0) }
            return (negative ? "-" : "") + prefix + body + suffix
        case .date(let formatter):
            // Excel counts days from 1899-12-30 (or 1904-01-01), ignoring time zones.
            let epoch: TimeInterval = date1904 ? -2_082_844_800 : -2_209_161_600
            return formatter.string(from: Date(timeIntervalSince1970: epoch + (value * 86_400).rounded()))
        }
    }

    static func general(_ value: Double, formatter: NumberFormatter) -> String {
        if value == value.rounded(), abs(value) < 1e15 {
            return String(Int64(value))
        }
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// Excel's General: up to 11 significant digits, no grouping.
    static func generalFormatter(locale: Locale) -> NumberFormatter {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.usesSignificantDigits = true
        formatter.maximumSignificantDigits = 11
        return formatter
    }

    private static func firstSection(of code: String) -> Substring {
        var inQuotes = false
        for index in code.indices {
            if code[index] == "\"" { inQuotes.toggle() }
            if code[index] == ";", !inQuotes { return code[..<index] }
        }
        return code[...]
    }

    private static func localeFormatter(date: DateFormatter.Style, time: DateFormatter.Style, locale: Locale) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateStyle = date
        formatter.timeStyle = time
        return formatter
    }

    private static func dateFormatter(code: Substring, locale: Locale) -> DateFormatter {
        let formatter = localeFormatter(date: .short, time: .none, locale: locale)
        formatter.dateFormat = dateFormat(fromExcel: code)
        return formatter
    }

    /// Translates an Excel date code ("dd/mm/yyyy h:mm AM/PM") into a Unicode date pattern.
    /// "m" means minutes after an hour or before seconds, months otherwise.
    static func dateFormat(fromExcel code: Substring) -> String {
        enum Token { case field(Character, Int), literal(String), ampm }
        var tokens: [Token] = []
        let characters = Array(code)
        var index = 0
        while index < characters.count {
            let character = characters[index]
            let lower = Character(character.lowercased())
            if code[code.index(code.startIndex, offsetBy: index)...].uppercased().hasPrefix("AM/PM") {
                tokens.append(.ampm); index += 5; continue
            }
            if code[code.index(code.startIndex, offsetBy: index)...].uppercased().hasPrefix("A/P") {
                tokens.append(.ampm); index += 3; continue
            }
            switch lower {
            case "y", "m", "d", "h", "s":
                var count = 1
                while index + count < characters.count, Character(characters[index + count].lowercased()) == lower { count += 1 }
                tokens.append(.field(lower, count))
                index += count
            case "\"":
                let close = characters[(index + 1)...].firstIndex(of: "\"") ?? characters.count
                tokens.append(.literal(String(characters[(index + 1)..<close])))
                index = close + 1
            case "\\":
                if index + 1 < characters.count { tokens.append(.literal(String(characters[index + 1]))) }
                index += 2
            case "[":
                // [$-409], [Red] and elapsed [h] carry nothing a fixed pattern can show.
                let close = characters[index...].firstIndex(of: "]") ?? characters.count
                index = close + 1
            case "_", "*":
                index += 2
            case "@", ";":
                index = characters.count
            default:
                tokens.append(.literal(String(character)))
                index += 1
            }
        }

        let twelveHour = tokens.contains { if case .ampm = $0 { true } else { false } }
        var pattern = ""
        for (position, token) in tokens.enumerated() {
            switch token {
            case .ampm:
                pattern += "a"
            case .literal(let text):
                pattern += text.contains(where: \.isLetter) || text.contains("'") ? "'\(text.replacingOccurrences(of: "'", with: "''"))'" : text
            case .field(let field, let count):
                switch field {
                case "y": pattern += count <= 2 ? "yy" : "yyyy"
                case "d": pattern += [1: "d", 2: "dd", 3: "EEE"][count] ?? "EEEE"
                case "h": pattern += String(repeating: twelveHour ? "h" : "H", count: min(count, 2))
                case "s": pattern += String(repeating: "s", count: min(count, 2))
                default:
                    let previous = tokens[..<position].last { if case .field = $0 { true } else { false } }
                    let next = tokens[(position + 1)...].first { if case .field = $0 { true } else { false } }
                    var afterHour = false
                    var beforeSecond = false
                    if case .field("h", _) = previous { afterHour = true }
                    if case .field("s", _) = next { beforeSecond = true }
                    if (afterHour || beforeSecond), count <= 2 {
                        pattern += String(repeating: "m", count: count)
                    } else {
                        pattern += [1: "M", 2: "MM", 3: "MMM", 4: "MMMM"][count] ?? "MMMMM"
                    }
                }
            }
        }
        return pattern
    }
}
