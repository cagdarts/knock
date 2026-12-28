// Draws the app icon (the menu bar bubble, knocking) and writes Resources/AppIcon.icns and docs/icon.png.
// Run: swift scripts/make-icon.swift
import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func drawIcon(size: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)

    // macOS icon grid: 824 pt body inside a 1024 canvas.
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
    NSGraphicsContext.saveGraphicsState()
    let drop = NSShadow()
    drop.shadowColor = color(0x000000, 0.3)
    drop.shadowBlurRadius = 24
    drop.shadowOffset = NSSize(width: 0, height: -10)
    drop.set()
    color(0x1B1B20).setFill()
    squircle.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: color(0x3A3A42), ending: color(0x141418))!.draw(in: squircle, angle: -90)

    // The bubble, with its tail at the bottom left.
    let bubble = NSBezierPath(roundedRect: NSRect(x: 252, y: 336, width: 420, height: 330), xRadius: 118, yRadius: 118)
    let tail = NSBezierPath()
    tail.move(to: NSPoint(x: 318, y: 390))
    tail.line(to: NSPoint(x: 318, y: 262))
    tail.curve(to: NSPoint(x: 470, y: 350), controlPoint1: NSPoint(x: 372, y: 276), controlPoint2: NSPoint(x: 424, y: 306))
    tail.close()
    bubble.append(tail)
    NSGraphicsContext.saveGraphicsState()
    bubble.addClip()
    NSGradient(starting: color(0xFFC766), ending: color(0xFF9F1C))!.draw(in: NSRect(x: 252, y: 262, width: 420, height: 404), angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Two knocks.
    for (radius, alpha) in [(118.0, 1.0), (212.0, 0.55)] {
        let arc = NSBezierPath()
        arc.appendArc(withCenter: NSPoint(x: 590, y: 584), radius: radius + 60, startAngle: 14, endAngle: 76)
        arc.lineWidth = 44
        arc.lineCapStyle = .round
        color(0xFFF3DC, alpha).setStroke()
        arc.stroke()
    }
    return rep
}

let iconset = URL(fileURLWithPath: "build/AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
for folder in [iconset.path, "Resources", "docs"] { try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true) }
func write(_ size: Int, _ path: String) throws {
    try drawIcon(size: size).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
for base in [16, 32, 128, 256, 512] {
    try write(base, "\(iconset.path)/icon_\(base)x\(base).png")
    try write(base * 2, "\(iconset.path)/icon_\(base)x\(base)@2x.png")
}
try write(256, "docs/icon.png")
let task = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"), arguments: ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"])
task.waitUntilExit()
print(task.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns" : "iconutil failed")
