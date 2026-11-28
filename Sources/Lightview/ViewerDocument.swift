import AppKit
import LightviewCore
import PDFKit

/// Plain text and Markdown are registered with the Editor role and save back in the encoding they
/// were read in. Every other type has the Viewer role, so AppKit never offers to save it.
@objc(ViewerDocument)
final class ViewerDocument: NSDocument {
    private(set) var content: LoadedContent?

    // Explicit Save, like a classic editor: a viewer should never rewrite a file the user only opened.
    override class var autosavesInPlace: Bool { false }

    // AppKit calls this on the main thread because concurrent reading is left off.
    override func read(from url: URL, ofType typeName: String) throws {
        try MainActor.assumeIsolated {
            content = try ContentLoader.load(url: url)
        }
    }

    override func data(ofType typeName: String) throws -> Data {
        let original: DecodedText
        switch content {
        case .plainText(let decoded), .markdown(let decoded): original = decoded
        default: throw CocoaError(.featureUnsupported)
        }
        guard let text = (windowControllers.first as? ViewerWindowController)?.editableText else {
            throw CocoaError(.fileWriteUnknown)
        }
        var updated = original
        updated.text = text
        return updated.encoded()
    }

    override func makeWindowControllers() {
        guard let content else { return }
        addWindowController(ViewerWindowController(content: content))
    }

    override func printOperation(withSettings printSettings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        let info = printInfo.copy() as! NSPrintInfo
        info.dictionary().addEntries(from: printSettings)
        switch content {
        case .pdf(let document):
            if let operation = document.printOperation(for: info, scalingMode: .pageScaleToFit, autoRotate: true) {
                return operation
            }
        case .richText, .plainText, .markdown:
            if let view = (windowControllers.first as? ViewerWindowController)?.printableView {
                return NSPrintOperation(view: view, printInfo: info)
            }
        case .spreadsheet, .quickLook, nil:
            break
        }
        throw CocoaError(.featureUnsupported, userInfo: [
            NSLocalizedDescriptionKey: "Printing isn’t available for this kind of file. Open it in its own app to print.",
        ])
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(printDocument(_:)) {
            switch content {
            case .spreadsheet, .quickLook: return false
            default: break
            }
        }
        if item.action == #selector(save(_:)) { return isEditableText && isDocumentEdited }
        return super.validateUserInterfaceItem(item)
    }

    private var isEditableText: Bool {
        switch content {
        case .plainText, .markdown: true
        default: false
        }
    }

    @objc func showInFinder(_ sender: Any?) {
        if let fileURL { NSWorkspace.shared.activateFileViewerSelecting([fileURL]) }
    }
}
