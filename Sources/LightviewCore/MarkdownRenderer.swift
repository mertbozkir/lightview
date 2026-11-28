import AppKit

/// Renders Markdown (CommonMark + GFM tables) to an attributed string for a read-only NSTextView,
/// using Foundation's built-in parser so the app carries no Markdown dependency or web view.
public enum MarkdownRenderer {
    public static func render(_ source: String, baseFontSize: CGFloat = 14) -> NSAttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false,
            interpretedSyntax: .full,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        guard let parsed = try? AttributedString(markdown: source, options: options) else {
            return NSAttributedString(string: source, attributes: [
                .font: NSFont.systemFont(ofSize: baseFontSize),
                .foregroundColor: NSColor.textColor,
            ])
        }
        var builder = Builder(baseSize: baseFontSize)
        for run in parsed.runs {
            builder.append(
                String(parsed[run.range].characters),
                block: run.presentationIntent,
                inline: run.inlinePresentationIntent ?? [],
                link: run.link
            )
        }
        return builder.finish()
    }
}

private struct Builder {
    let baseSize: CGFloat
    let output = NSMutableAttributedString()
    var currentBlock: PresentationIntent?
    var currentParagraph: [NSAttributedString.Key: Any] = [:]
    var tables: [Int: NSTextTable] = [:]
    var startedItems: Set<Int> = []

    init(baseSize: CGFloat) {
        self.baseSize = baseSize
    }

    mutating func append(
        _ text: String,
        block: PresentationIntent?,
        inline: InlinePresentationIntent,
        link: URL?
    ) {
        let components = block?.components ?? []
        if block != currentBlock {
            if output.length > 0 {
                // The paragraph separator belongs to the paragraph it ends, so it takes that style.
                output.append(NSAttributedString(string: "\n", attributes: currentParagraph))
            }
            currentBlock = block
            currentParagraph = paragraphAttributes(for: components)
            if let marker = listMarker(for: components) {
                output.append(NSAttributedString(string: marker, attributes: currentParagraph))
            }
        }

        var runText = text
        if components.first.map({ if case .codeBlock = $0.kind { true } else { false } }) == true,
           runText.hasSuffix("\n") {
            runText.removeLast()
        }
        // A Markdown hard break stays inside the paragraph; "\n" would start a new one.
        if inline.contains(.lineBreak) { runText = "\u{2028}" }

        var attributes = currentParagraph
        attributes[.font] = font(for: components, inline: inline)
        if inline.contains(.code) {
            attributes[.backgroundColor] = NSColor.quaternaryLabelColor
        }
        if inline.contains(.strikethrough) {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        if let link {
            attributes[.link] = link
        }
        output.append(NSAttributedString(string: runText, attributes: attributes))
    }

    func finish() -> NSAttributedString {
        output
    }

    // MARK: - Block styling

    private mutating func paragraphAttributes(for components: [PresentationIntent.IntentType]) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.paragraphSpacing = baseSize * 0.7
        style.lineHeightMultiple = 1.15
        var attributes: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor.textColor]

        let listDepth = components.filter { if case .listItem = $0.kind { true } else { false } }.count
        if listDepth > 0 {
            let indent = CGFloat(listDepth) * baseSize * 1.6
            style.headIndent = indent
            style.firstLineHeadIndent = indent - baseSize * 1.2
            style.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
            style.paragraphSpacing = baseSize * 0.3
        }

        for component in components {
            switch component.kind {
            case .header:
                style.paragraphSpacingBefore = output.length > 0 ? baseSize * 0.9 : 0
                style.paragraphSpacing = baseSize * 0.4
            case .codeBlock:
                style.headIndent += baseSize
                style.firstLineHeadIndent += baseSize
                style.lineHeightMultiple = 1.0
                attributes[.backgroundColor] = NSColor.quaternaryLabelColor
            case .blockQuote:
                style.headIndent += baseSize * 1.2
                style.firstLineHeadIndent += baseSize * 1.2
                attributes[.foregroundColor] = NSColor.secondaryLabelColor
            case .thematicBreak:
                style.alignment = .center
                attributes[.foregroundColor] = NSColor.tertiaryLabelColor
            case .tableCell(let column):
                if let table = tableFor(components), let row = rowIndex(in: components) {
                    let cell = NSTextTableBlock(table: table, startingRow: row, rowSpan: 1, startingColumn: column, columnSpan: 1)
                    cell.setWidth(0.5, type: .absoluteValueType, for: .border)
                    cell.setBorderColor(.separatorColor)
                    cell.setWidth(baseSize * 0.4, type: .absoluteValueType, for: .padding)
                    if row == 0 { cell.backgroundColor = .quaternaryLabelColor }
                    style.textBlocks = [cell]
                    style.paragraphSpacing = 0
                }
            default:
                break
            }
        }
        attributes[.paragraphStyle] = style
        return attributes
    }

    private mutating func tableFor(_ components: [PresentationIntent.IntentType]) -> NSTextTable? {
        for component in components {
            if case .table(let columns) = component.kind {
                if let existing = tables[component.identity] { return existing }
                let table = NSTextTable()
                table.numberOfColumns = columns.count
                table.collapsesBorders = true
                table.layoutAlgorithm = .automaticLayoutAlgorithm
                tables[component.identity] = table
                return table
            }
        }
        return nil
    }

    private func rowIndex(in components: [PresentationIntent.IntentType]) -> Int? {
        for component in components {
            switch component.kind {
            case .tableHeaderRow: return 0
            case .tableRow(let index): return index
            default: continue
            }
        }
        return nil
    }

    /// Bullet or number for the first paragraph of a list item. Components run innermost first, so
    /// a paragraph directly inside a list item is `[paragraph, listItem, list, ...]`; later
    /// paragraphs of the same item get no second marker.
    private mutating func listMarker(for components: [PresentationIntent.IntentType]) -> String? {
        guard components.count >= 3, case .paragraph = components[0].kind,
              case .listItem(let ordinal) = components[1].kind,
              startedItems.insert(components[1].identity).inserted else { return nil }
        if case .orderedList = components[2].kind { return "\(ordinal).\t" }
        return "•\t"
    }

    // MARK: - Fonts

    private func font(for components: [PresentationIntent.IntentType], inline: InlinePresentationIntent) -> NSFont {
        var size = baseSize
        var bold = false
        var monospaced = false
        for component in components {
            switch component.kind {
            case .header(let level):
                let scale: [CGFloat] = [1.9, 1.5, 1.25, 1.1, 1.0, 0.9]
                size = baseSize * scale[min(max(level, 1), 6) - 1]
                bold = true
            case .codeBlock:
                monospaced = true
                size = baseSize * 0.9
            case .tableHeaderRow:
                bold = true
            default:
                break
            }
        }
        if inline.contains(.code) {
            monospaced = true
            size *= 0.92
        }
        if inline.contains(.stronglyEmphasized) { bold = true }

        var font = monospaced
            ? NSFont.monospacedSystemFont(ofSize: size, weight: bold ? .semibold : .regular)
            : NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
        if inline.contains(.emphasized) {
            let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.italic))
            font = NSFont(descriptor: descriptor, size: size) ?? font
        }
        return font
    }
}
