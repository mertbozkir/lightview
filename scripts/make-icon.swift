// Draws the Lightview app icon: a stack of pages under a glass lens with a spot of light.
//
//   swift scripts/make-icon.swift Resources/Lightview.iconset
//   iconutil -c icns Resources/Lightview.iconset -o Resources/Lightview.icns
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Lightview.iconset")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// Draws on a 1024-point canvas; macOS icons keep the body inside an 824-point rounded square.
func drawIcon(in context: CGContext) {
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let bodyPath = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

    // Body with a soft drop shadow.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35).cgColor)
    context.addPath(bodyPath)
    context.setFillColor(color(0x1B2A4A).cgColor)
    context.fillPath()
    context.restoreGState()

    // Dusk-to-dawn gradient: the "light" in Lightview.
    context.saveGState()
    context.addPath(bodyPath)
    context.clip()
    let sky = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [
        color(0x2B5BD7).cgColor, color(0x4F8DF5).cgColor, color(0x8FD3FF).cgColor,
    ] as CFArray, locations: [0, 0.55, 1])!
    context.drawLinearGradient(sky, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
    // Glow from the upper right, where the lens catches the light.
    let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [
        color(0xFFF4D6, 0.85).cgColor, color(0xFFF4D6, 0).cgColor,
    ] as CFArray, locations: [0, 1])!
    context.drawRadialGradient(glow, startCenter: CGPoint(x: 760, y: 780), startRadius: 0, endCenter: CGPoint(x: 760, y: 780), endRadius: 420, options: [])
    context.restoreGState()

    // Back page, tilted.
    func page(_ rect: CGRect, angle: CGFloat, fill: NSColor, lines: Bool) {
        context.saveGState()
        context.translateBy(x: rect.midX, y: rect.midY)
        context.rotate(by: angle)
        let local = CGRect(x: -rect.width / 2, y: -rect.height / 2, width: rect.width, height: rect.height)
        let fold: CGFloat = 70
        let outline = CGMutablePath()
        outline.move(to: CGPoint(x: local.minX, y: local.minY))
        outline.addLine(to: CGPoint(x: local.maxX, y: local.minY))
        outline.addLine(to: CGPoint(x: local.maxX, y: local.maxY - fold))
        outline.addLine(to: CGPoint(x: local.maxX - fold, y: local.maxY))
        outline.addLine(to: CGPoint(x: local.minX, y: local.maxY))
        outline.closeSubpath()
        context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x0B1A3A, 0.35).cgColor)
        context.addPath(outline)
        context.setFillColor(fill.cgColor)
        context.fillPath()
        context.setShadow(offset: .zero, blur: 0, color: nil)

        // Folded corner.
        let corner = CGMutablePath()
        corner.move(to: CGPoint(x: local.maxX, y: local.maxY - fold))
        corner.addLine(to: CGPoint(x: local.maxX - fold, y: local.maxY - fold))
        corner.addLine(to: CGPoint(x: local.maxX - fold, y: local.maxY))
        corner.closeSubpath()
        context.addPath(corner)
        context.setFillColor(color(0xD5E0F2).cgColor)
        context.fillPath()

        if lines {
            let inset: CGFloat = 52
            // Title bar of the page, then text lines, then a small table: a document, a sheet and
            // a slide in one picture.
            context.setFillColor(color(0x2B5BD7).cgColor)
            context.fill(CGRect(x: local.minX + inset, y: local.maxY - 120, width: 190, height: 26))
            context.setFillColor(color(0xB9C7DE).cgColor)
            var y = local.maxY - 175
            for width in [0.92, 0.84, 0.9, 0.6] {
                context.fill(CGRect(x: local.minX + inset, y: y, width: (local.width - inset * 2) * width, height: 16))
                y -= 40
            }
            let table = CGRect(x: local.minX + inset, y: local.minY + inset, width: local.width - inset * 2, height: 150)
            context.setStrokeColor(color(0xB9C7DE).cgColor)
            context.setLineWidth(6)
            context.stroke(table)
            context.move(to: CGPoint(x: table.minX, y: table.midY)); context.addLine(to: CGPoint(x: table.maxX, y: table.midY))
            context.move(to: CGPoint(x: table.minX + table.width / 3, y: table.minY)); context.addLine(to: CGPoint(x: table.minX + table.width / 3, y: table.maxY))
            context.move(to: CGPoint(x: table.minX + table.width * 2 / 3, y: table.minY)); context.addLine(to: CGPoint(x: table.minX + table.width * 2 / 3, y: table.maxY))
            context.strokePath()
        }
        context.restoreGState()
    }
    page(CGRect(x: 300, y: 250, width: 400, height: 520), angle: 0.16, fill: color(0xE8EEF8), lines: false)
    page(CGRect(x: 250, y: 215, width: 420, height: 540), angle: -0.05, fill: color(0xFFFFFF), lines: true)

    // Lens: a glass disc with a warm rim, its handle pointing to the lower right.
    let center = CGPoint(x: 640, y: 420)
    let radius: CGFloat = 150
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: color(0x0B1A3A, 0.45).cgColor)
    context.setLineCap(.round)
    context.setLineWidth(64)
    context.setStrokeColor(color(0x23314F).cgColor)
    context.move(to: CGPoint(x: center.x + radius * 0.72, y: center.y - radius * 0.72))
    context.addLine(to: CGPoint(x: center.x + radius * 1.55, y: center.y - radius * 1.55))
    context.strokePath()
    context.restoreGState()

    context.saveGState()
    context.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    context.clip()
    let glass = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [
        color(0xFFFFFF, 0.65).cgColor, color(0xCFE6FF, 0.35).cgColor, color(0x9CC8FF, 0.45).cgColor,
    ] as CFArray, locations: [0, 0.5, 1])!
    context.drawLinearGradient(glass, start: CGPoint(x: center.x - radius, y: center.y + radius), end: CGPoint(x: center.x + radius, y: center.y - radius), options: [])
    // The spot of light.
    let spark = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [
        color(0xFFF6D8, 1).cgColor, color(0xFFE08A, 0.6).cgColor, color(0xFFE08A, 0).cgColor,
    ] as CFArray, locations: [0, 0.35, 1])!
    let sparkCenter = CGPoint(x: center.x - radius * 0.35, y: center.y + radius * 0.35)
    context.drawRadialGradient(spark, startCenter: sparkCenter, startRadius: 0, endCenter: sparkCenter, endRadius: radius * 0.75, options: [])
    context.restoreGState()

    context.setLineWidth(30)
    context.setStrokeColor(color(0xF6B73C).cgColor)
    context.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    context.setLineWidth(8)
    context.setStrokeColor(color(0xFFE3A3).cgColor)
    context.strokeEllipse(in: CGRect(x: center.x - radius + 13, y: center.y - radius + 13, width: (radius - 13) * 2, height: (radius - 13) * 2))
}

func png(pixels: Int) throws -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    let cg = context.cgContext
    cg.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    cg.interpolationQuality = .high
    drawIcon(in: cg)
    context.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        try png(pixels: points * scale).write(to: output.appending(path: name))
    }
}
print("wrote \(output.path)")
