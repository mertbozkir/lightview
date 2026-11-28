import AppKit
import LightviewCore
import PDFKit

/// A read-only document. Lightview registers every type with the Viewer role, so AppKit never
/// offers to save, autosave or rename.
@objc(ViewerDocument)
final class ViewerDocument: NSDocument {
    private(set) var content: LoadedContent?

    override class var autosavesInPlace: Bool { false }

    // AppKit calls this on the main thread because concurrent reading is left off.
    override func read(from url: URL, ofType typeName: String) throws {
        try MainActor.assumeIsolated {
            content = try ContentLoader.load(url: url)
        }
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
        case .richText, .plainText:
            if let view = (windowControllers.first as? ViewerWindowController)?.printableView {
                return NSPrintOperation(view: view, printInfo: info)
            }
        case .quickLook, nil:
            break
        }
        throw CocoaError(.featureUnsupported, userInfo: [
            NSLocalizedDescriptionKey: "Printing isn’t available for this kind of file. Open it in its own app to print.",
        ])
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(printDocument(_:)), case .quickLook = content { return false }
        return super.validateUserInterfaceItem(item)
    }

    @objc func showInFinder(_ sender: Any?) {
        if let fileURL { NSWorkspace.shared.activateFileViewerSelecting([fileURL]) }
    }
}
