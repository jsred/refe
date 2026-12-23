import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1])
for n in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let s = n * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: s, pixelsHigh: s,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = ctx
        ctx.cgContext.scaleBy(x: CGFloat(s)/1024, y: CGFloat(s)/1024)
        let base = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 190, yRadius: 190)
        NSGraphicsContext.saveGraphicsState()
        ctx.cgContext.setShadow(offset: CGSize(width: 0, height: -16), blur: 30, color: NSColor.black.withAlphaComponent(0.35).cgColor)
        NSColor.white.setFill()
        base.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: NSColor(srgbRed: 0.43, green: 0.48, blue: 1, alpha: 1),
                   ending: NSColor(srgbRed: 0.18, green: 0.20, blue: 0.76, alpha: 1))!.draw(in: base, angle: -70)
        ctx.cgContext.translateBy(x: 512, y: 512)
        for (angle, color) in [(0.29, NSColor(srgbRed: 1, green: 0.59, blue: 0.32, alpha: 1)),
                               (-0.21, NSColor(srgbRed: 0.77, green: 0.93, blue: 0.61, alpha: 1)),
                               (0.045, NSColor.white)] {
            NSGraphicsContext.saveGraphicsState()
            ctx.cgContext.rotate(by: angle)
            ctx.cgContext.setShadow(offset: CGSize(width: 0, height: -10), blur: 20, color: NSColor.black.withAlphaComponent(0.25).cgColor)
            color.setFill()
            NSBezierPath(roundedRect: NSRect(x: -212, y: -270, width: 424, height: 540), xRadius: 52, yRadius: 52).fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        ctx.cgContext.rotate(by: 0.045)
        let font = NSFont(name: "Georgia-BoldItalic", size: 400) ?? .boldSystemFont(ofSize: 400)
        let text = NSAttributedString(string: "R", attributes: [.font: font,
            .foregroundColor: NSColor(srgbRed: 0.25, green: 0.29, blue: 0.85, alpha: 1)])
        let rect = text.boundingRect(with: NSSize(width: 800, height: 800), options: .usesDeviceMetrics)
        text.draw(at: NSPoint(x: -rect.midX, y: -font.capHeight / 2 + font.descender))
        NSGraphicsContext.restoreGraphicsState()
        let file = "icon_\(n)x\(n)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(file))
    }
}
