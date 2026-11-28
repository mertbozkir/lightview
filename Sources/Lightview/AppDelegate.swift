import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let recentMenu = NSMenu(title: "Open Recent")
    private weak var layoutWindow: NSWindow?
    /// The Open panel is a window too: closing it with no document window yet would quit the app
    /// before the chosen file opens. Hold the quit until the panel and its opens are done.
    private(set) var isChoosingFiles = false
    private(set) var pendingOpens = 0

    func applicationWillFinishLaunching(_ notification: Notification) {
        recentMenu.delegate = self
        NSApp.mainMenu = MainMenu.make(recentMenu: recentMenu)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !isChoosingFiles && pendingOpens == 0
    }

    func applicationDidUpdate(_ notification: Notification) {
        guard let keyWindow = NSApp.keyWindow else { return }
        let selected = keyWindow.tabGroup?.selectedWindow ?? keyWindow
        guard selected !== layoutWindow else { return }
        layoutWindow = selected
        (selected.windowController as? ViewerWindowController)?.applyPreferredLayout()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let candidate = sender.modalWindow ?? sender.keyWindow ?? sender.mainWindow
            ?? sender.orderedWindows.first { $0.windowController is ViewerWindowController }
            ?? sender.windows.first { $0.windowController is ViewerWindowController }
        guard let candidate else { return true }

        let window = candidate.tabGroup?.selectedWindow ?? candidate
        if sender.isHidden {
            sender.unhide(nil)
        }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        sender.activate()
        window.makeKeyAndOrderFront(nil)
        return false
    }

    // Launched with no file (Dock, Spotlight, `open -a`): ask for one, like Preview does.
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        presentOpenPanel()
        return true
    }

    private func presentOpenPanel() {
        isChoosingFiles = true
        NSDocumentController.shared.beginOpenPanel { [weak self] urls in
            guard let self else { return }
            isChoosingFiles = false
            for url in urls ?? [] { open(url) }
            quitIfNothingIsOpen()
        }
    }

    func open(_ url: URL) {
        pendingOpens += 1
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { [weak self] _, _, error in
            if let error { NSApp.presentError(error) }
            guard let self else { return }
            pendingOpens -= 1
            quitIfNothingIsOpen()
        }
    }

    /// Cancelling the panel, or every chosen file failing, leaves nothing to show.
    private func quitIfNothingIsOpen() {
        if !isChoosingFiles, pendingOpens == 0, NSDocumentController.shared.documents.isEmpty {
            NSApp.terminate(nil)
        }
    }

    // MARK: Open Recent

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let urls = NSDocumentController.shared.recentDocumentURLs
        for url in urls {
            let item = NSMenuItem(title: url.lastPathComponent, action: #selector(openRecent(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = url
            item.image = NSWorkspace.shared.icon(forFile: url.path)
            item.image?.size = NSSize(width: 16, height: 16)
            menu.addItem(item)
        }
        if !urls.isEmpty { menu.addItem(.separator()) }
        let clear = NSMenuItem(title: "Clear Menu", action: #selector(NSDocumentController.clearRecentDocuments(_:)), keyEquivalent: "")
        clear.target = NSDocumentController.shared
        clear.isEnabled = !urls.isEmpty
        menu.addItem(clear)
    }

    @objc private func openRecent(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { open(url) }
    }
}
