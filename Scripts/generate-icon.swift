import AppKit

// Original overlapping-card mark. Render every size from the same native paths.
// Usage: swift Scripts/generate-icon.swift /absolute/path/AppIcon.iconset
let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let pixels = points * scale
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    (AffineTransform(scale: Double(pixels) / 1024) as NSAffineTransform).concat()
    let background = NSBezierPath(roundedRect: NSRect(x: 64, y: 64, width: 896, height: 896), xRadius: 202, yRadius: 202)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow(); shadow.shadowColor = NSColor.black.withAlphaComponent(0.18); shadow.shadowBlurRadius = 24; shadow.shadowOffset = NSSize(width: 0, height: -12); shadow.set()
    NSColor(calibratedRed: 0.25, green: 0.30, blue: 0.88, alpha: 1).setFill(); background.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [NSColor(calibratedRed: 0.20, green: 0.60, blue: 0.98, alpha: 1), NSColor(calibratedRed: 0.36, green: 0.23, blue: 0.79, alpha: 1)])!.draw(in: background, angle: -55)
    NSColor.white.withAlphaComponent(0.25).setStroke(); background.lineWidth = 3; background.stroke()
    let back = NSBezierPath(roundedRect: NSRect(x: 230, y: 204, width: 440, height: 530), xRadius: 64, yRadius: 64)
    NSColor.white.withAlphaComponent(0.33).setFill(); back.fill()
    NSColor.white.withAlphaComponent(0.35).setStroke(); back.lineWidth = 3; back.stroke()
    let front = NSBezierPath(roundedRect: NSRect(x: 354, y: 320, width: 440, height: 530), xRadius: 64, yRadius: 64)
    NSGraphicsContext.saveGraphicsState()
    let paperShadow = NSShadow(); paperShadow.shadowColor = NSColor(calibratedRed: 0.12, green: 0.10, blue: 0.40, alpha: 0.25); paperShadow.shadowBlurRadius = 35; paperShadow.shadowOffset = NSSize(width: 0, height: -18); paperShadow.set()
    NSColor.white.setFill(); front.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [.white, NSColor(calibratedRed: 0.91, green: 0.94, blue: 1, alpha: 1)])!.draw(in: front, angle: -90)
    for (y, width, alpha) in [(688.0, 244.0, 0.85), (578.0, 244.0, 0.36), (468.0, 156.0, 0.36)] {
        let line = NSBezierPath(roundedRect: NSRect(x: 448, y: y, width: width, height: 30), xRadius: 15, yRadius: 15)
        NSColor(calibratedRed: 0.31, green: 0.38, blue: 0.80, alpha: alpha).setFill(); line.fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    let suffix = scale == 2 ? "@2x" : ""
    try bitmap.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
}
