import AppKit
import LightviewCore
import Testing
@testable import Lightview

/// Opens every sample through the real document pipeline, lays its window out offscreen and writes
/// a PNG to build/snapshots/ for review. Quick Look draws in another process, so its snapshots are
/// expected to be blank; for those the test only checks that the viewer loads.
@MainActor
struct RenderSmokeTests {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let samples = root.appending(path: "samples")
    static let output = root.appending(path: "build/snapshots")

    @Test(arguments: [
        "sample.pdf", "sample.md", "sample.txt", "sample.json", "sample.swift", "sample.rtf",
        "sample.csv", "sample.docx", "sample.doc", "sample.xlsx", "sample.xls", "sample.pptx", "sample.ppt",
    ])
    func sampleOpensAndRenders(name: String) throws {
        let url = Self.samples.appending(path: name)
        let document = ViewerDocument()
        try document.read(from: url, ofType: "")
        document.makeWindowControllers()
        let window = try #require(document.windowControllers.first?.window)
        window.setFrame(NSRect(x: -10_000, y: 0, width: 900, height: 700), display: false)
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()

        let view = try #require(window.contentView)
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try FileManager.default.createDirectory(at: Self.output, withIntermediateDirectories: true)
        try #require(bitmap.representation(using: .png, properties: [:]))
            .write(to: Self.output.appending(path: "\(name).png"))
        window.close()
    }
}
