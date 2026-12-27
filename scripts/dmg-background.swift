// Draws the picture behind the installer window. Usage: swift scripts/dmg-background.swift <folder>
import AppKit

let size = NSSize(width: 600, height: 380), folder = URL(filePath: CommandLine.arguments[1])

func draw(scale: CGFloat, to name: String) {
    let image = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    image.size = size
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    // Finder writes the names in black or white, depending on the Mac. Both can be read on this blue.
    NSGradient(starting: NSColor(srgbRed: 0.36, green: 0.55, blue: 0.80, alpha: 1), ending: NSColor(srgbRed: 0.45, green: 0.64, blue: 0.87, alpha: 1))!
        .draw(in: NSRect(origin: .zero, size: size), angle: 90)
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    NSAttributedString(string: "Drag Cove Dock into Applications", attributes: [
        .font: NSFont.systemFont(ofSize: 20, weight: .semibold), .foregroundColor: NSColor.white, .paragraphStyle: style,
    ]).draw(in: NSRect(x: 0, y: 306, width: size.width, height: 30))
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 268, y: 190)); arrow.line(to: NSPoint(x: 332, y: 190))
    arrow.move(to: NSPoint(x: 314, y: 208)); arrow.line(to: NSPoint(x: 332, y: 190)); arrow.line(to: NSPoint(x: 314, y: 172))
    arrow.lineWidth = 5
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    NSColor.white.withAlphaComponent(0.9).setStroke()
    arrow.stroke()
    try! image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: name))
}
draw(scale: 1, to: "background.png")
draw(scale: 2, to: "background@2x.png")
