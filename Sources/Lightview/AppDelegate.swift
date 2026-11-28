import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let recentMenu = NSMenu(title: "Open Recent")
    private weak var layoutWindow: NSWindow?

    func applicationWillFinishLaunching(_ notification: Notification) {
        recentMenu.delegate = self
        NSApp.mainMenu = MainMenu.make(recentMenu: recentMenu)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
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
        let controller = NSDocumentController.shared
        controller.beginOpenPanel { urls in
            guard let urls, !urls.isEmpty else {
                // Nothing to show: quitting matches "quit when the last window closes".
                if controller.documents.isEmpty { NSApp.terminate(nil) }
                return
            }
            for url in urls { Self.open(url) }
        }
    }

    static func open(_ url: URL) {
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
            if let error { NSApp.presentError(error) }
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
        if let url = sender.representedObject as? URL { Self.open(url) }
    }
}
