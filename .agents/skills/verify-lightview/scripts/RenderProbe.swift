import AppKit
import PDFKit
import Vision

@MainActor
final class RenderProbe {
    private let start = ProcessInfo.processInfo.systemUptime
    private let expected: String
    private let filename: String
    private var timer: Timer?
    private var checking = false
    private var opened = false
    private var choseFromPanel = false

    init(expected: String, filename: String) {
        self.expected = expected
        self.filename = filename
    }

    func begin() {
        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.add(timer, forMode: .modalPanel)
    }

    private func check() {
        // Panel mode: answer the launch Open panel in the order a click on Open does in the sandbox:
        // the panel window goes away first, then its completion opens the file. With no document
        // window yet, that gap is where an app that quits after its last window can quit too early.
        if !choseFromPanel, let path = UserDefaults.standard.string(forKey: "LightviewVerifyPanelFile"),
           let panel = NSApp.windows.first(where: { $0 is NSOpenPanel && $0.isVisible }) as? NSOpenPanel {
            choseFromPanel = true
            report("panel_shown")
            panel.orderOut(nil)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    (NSApp.delegate as? AppDelegate)?.open(URL(fileURLWithPath: path))
                    panel.cancel(nil)
                }
            }
        }
        if let modal = NSApp.modalWindow, !(modal is NSOpenPanel), let content = modal.contentView {
            fail("unexpected modal: \(visibleText(in: content).joined(separator: " | "))")
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        guard elapsed < 25 else {
            if let window = documentWindow, let image = capture(window) {
                writeScreenshot(image)
            }
            let windows = NSApp.windows.filter(\.isVisible).map {
                "\(type(of: $0)): \($0.title)"
            }
            fail("expected visible content within 25 s. Windows: \(windows)")
        }
        guard !checking, let window = documentWindow else { return }

        if !opened {
            let size = (UserDefaults.standard.string(forKey: "LightviewVerifyContentSize") ?? "")
                .split(separator: "x").compactMap { Double($0) }
            if size.count == 2 { window.setContentSize(NSSize(width: size[0], height: size[1])) }
            let sheet = UserDefaults.standard.integer(forKey: "LightviewVerifySheet")
            if sheet > 0 { selectSheet(sheet - 1, in: window) }
            let page = UserDefaults.standard.integer(forKey: "LightviewVerifyPDFPage")
            if page > 0, let pdf = window.contentViewController as? PDFViewController,
               let destination = pdf.pdfView.document?.page(at: page - 1) {
                if pdf.splitViewItems.first?.isCollapsed == true {
                    pdf.toggleSidebar(nil)
                }
                pdf.pdfView.go(to: destination)
            }
            report(String(format: "window_ms=%.0f", elapsed * 1000))
            opened = true
        }
        guard let image = capture(window),
              let content = image.cropping(to: CGRect(x: 0, y: 90, width: image.width, height: image.height - 90))
        else { return }

        checking = true
        let expected = expected
        DispatchQueue.global(qos: .userInitiated).async {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .fast
            request.usesLanguageCorrection = false
            do {
                try VNImageRequestHandler(cgImage: content).perform([request])
                let text = request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ") ?? ""
                let found = text.localizedCaseInsensitiveContains(expected)
                Task { @MainActor in
                    self.checking = false
                    if found { self.finish(window: window, image: image, elapsed: elapsed, text: text) }
                }
            } catch {
                Task { @MainActor in self.fail("OCR failed: \(error)") }
            }
        }
    }

    private func finish(window: NSWindow, image: CGImage, elapsed: TimeInterval, text: String) {
        timer?.invalidate()
        report(String(format: "content_ms=%.0f", elapsed * 1000))
        report("visible_text=\(text.prefix(180))")
        report("pid=\(ProcessInfo.processInfo.processIdentifier)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            self.writeScreenshot(self.capture(window) ?? image)
            self.report("closing_last_window")
            window.performClose(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                self.fail("app kept running after closing its last document")
            }
        }
    }

    private func selectSheet(_ index: Int, in window: NSWindow) {
        guard let sheets = window.contentViewController as? SheetViewController else { return }
        if sheets.loadState == .opening {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.selectSheet(index, in: window) }
        } else {
            sheets.load(sheet: index)
        }
    }

    private var documentWindow: NSWindow? {
        NSApp.windows.first {
            $0.isVisible && ($0.windowController?.document as? NSDocument)?.fileURL?.lastPathComponent == filename
        }
    }

    private func capture(_ window: NSWindow) -> CGImage? {
        CGWindowListCreateImage(
            .null, .optionIncludingWindow, CGWindowID(window.windowNumber),
            UserDefaults.standard.bool(forKey: "LightviewVerifyGallery") ? [.bestResolution] : [.boundsIgnoreFraming, .bestResolution]
        )
    }

    private func writeScreenshot(_ image: CGImage) {
        let directory = FileManager.default.temporaryDirectory
        let url = directory.appendingPathComponent("lightview-verification-\(ProcessInfo.processInfo.processIdentifier).png")
        do {
            guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                fail("could not encode screenshot")
            }
            try png.write(to: url)
        } catch {
            fail("could not save screenshot: \(error)")
        }

        report("screenshot=\(url.path)")
    }

    private func visibleText(in view: NSView) -> [String] {
        let ownText = (view as? NSTextField).map { [$0.stringValue] } ?? []
        return ownText + view.subviews.flatMap { visibleText(in: $0) }
    }

    private func report(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }

    private func fail(_ reason: String) -> Never {
        report("FAIL: \(reason)")
        exit(EXIT_FAILURE)
    }
}
