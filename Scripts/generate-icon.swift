import AppKit

// Original vector construction; all bitmap sizes are rendered directly from these paths.
let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let pixels = points * scale
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let transform = AffineTransform(scale: Double(pixels) / 1024)
    (transform as NSAffineTransform).concat()
    let background = NSBezierPath(roundedRect: NSRect(x: 64, y: 64, width: 896, height: 896), xRadius: 202, yRadius: 202)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow(); shadow.shadowColor = NSColor.black.withAlphaComponent(0.12); shadow.shadowBlurRadius = 28; shadow.shadowOffset = NSSize(width: 0, height: -12); shadow.set()
    NSColor(calibratedWhite: 0.96, alpha: 1).setFill(); background.fill()
    NSGraphicsContext.restoreGraphicsState()
    let paper = NSBezierPath(roundedRect: NSRect(x: 288, y: 208, width: 448, height: 596), xRadius: 56, yRadius: 56)
    NSColor.white.setFill(); paper.fill()
    let ink = NSColor(calibratedRed: 0.16, green: 0.18, blue: 0.18, alpha: 1)
    ink.setStroke(); paper.lineWidth = 28; paper.stroke()
    let clip = NSBezierPath(roundedRect: NSRect(x: 408, y: 750, width: 208, height: 98), xRadius: 34, yRadius: 34)
    NSColor(calibratedWhite: 0.96, alpha: 1).setFill(); clip.fill()
    ink.setStroke(); clip.lineWidth = 26; clip.stroke()
    for (y, width, color) in [(610.0, 266.0, ink), (498.0, 214.0, ink.withAlphaComponent(0.45)), (386.0, 266.0, NSColor(calibratedRed: 0.12, green: 0.43, blue: 0.94, alpha: 1))] {
        let line = NSBezierPath(roundedRect: NSRect(x: 379, y: y, width: width, height: 28), xRadius: 14, yRadius: 14)
        color.setFill(); line.fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    let suffix = scale == 2 ? "@2x" : ""
    try bitmap.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
}
