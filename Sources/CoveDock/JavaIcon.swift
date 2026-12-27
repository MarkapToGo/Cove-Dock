import AppKit
import SwiftUI

/// Java starts programs such as Minecraft without an app around them, so macOS shows them as a black box with "exec".
/// They get a cup of coffee instead, unless the program has set an icon itself.
enum JavaIcon {
    static func isWanted(for path: String, icon: NSImage) -> Bool {
        ["java", "javaw"].contains(URL(filePath: path).lastPathComponent) && look(of: icon) == look(of: NSWorkspace.shared.icon(for: .unixExecutable))
    }

    /// Small, because only a different picture matters.
    private static func look(of icon: NSImage) -> Data? {
        guard let small = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: small)
        icon.draw(in: NSRect(x: 0, y: 0, width: 32, height: 32))
        return small.tiffRepresentation
    }

    static func draw(isDark: Bool) -> NSImage {
        NSImage(size: NSSize(width: 512, height: 512), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha) }
            func fill(_ path: CGPath, _ top: CGColor, _ bottom: CGColor) {
                guard let colors = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [top, bottom] as CFArray, locations: nil) else { return }
                let box = path.boundingBox
                context.saveGState()
                context.addPath(path)
                context.clip()
                context.drawLinearGradient(colors, start: CGPoint(x: 0, y: box.maxY), end: CGPoint(x: 0, y: box.minY), options: [])
                context.restoreGState()
            }
            // The tile has the size and corners of Apple's icons.
            let box = CGRect(x: 50, y: 50, width: 412, height: 412)
            let tile = RoundedRectangle(cornerRadius: 94, style: .continuous).path(in: box).cgPath
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: -5), blur: 10, color: color(0, 0.3))
            context.addPath(tile)
            context.setFillColor(color(isDark ? 0x1D1D20 : 0xF3F4F7))
            context.fillPath()
            context.restoreGState()
            fill(tile, color(isDark ? 0x38383C : 0xFFFFFF), color(isDark ? 0x19191B : 0xE3E7EE))
            context.addPath(tile.copy(strokingWithWidth: 2, lineCap: .round, lineJoin: .round, miterLimit: 1))
            context.setFillColor(color(0xFFFFFF, isDark ? 0.14 : 0.7))
            context.fillPath()

            let top = color(isDark ? 0x7DB5F5 : 0x4C8FDB), bottom = color(isDark ? 0x3F7FCB : 0x23589C)
            // Handle, cup and saucer.
            let ring = CGPath(roundedRect: CGRect(x: 296, y: 176, width: 82, height: 74), cornerWidth: 36, cornerHeight: 36, transform: nil)
            fill(ring.copy(strokingWithWidth: 21, lineCap: .round, lineJoin: .round, miterLimit: 1), top, bottom)
            let cup = CGMutablePath()
            cup.move(to: CGPoint(x: 148, y: 272))
            cup.addLine(to: CGPoint(x: 326, y: 272))
            cup.addQuadCurve(to: CGPoint(x: 336, y: 262), control: CGPoint(x: 336, y: 272))
            cup.addCurve(to: CGPoint(x: 270, y: 148), control1: CGPoint(x: 336, y: 200), control2: CGPoint(x: 318, y: 148))
            cup.addLine(to: CGPoint(x: 204, y: 148))
            cup.addCurve(to: CGPoint(x: 138, y: 262), control1: CGPoint(x: 156, y: 148), control2: CGPoint(x: 138, y: 200))
            cup.addQuadCurve(to: CGPoint(x: 148, y: 272), control: CGPoint(x: 138, y: 272))
            cup.closeSubpath()
            fill(cup, top, bottom)
            fill(CGPath(roundedRect: CGRect(x: 128, y: 110, width: 218, height: 20), cornerWidth: 10, cornerHeight: 10, transform: nil), bottom, bottom)

            // Steam.
            for (x, low, high) in [(190.0, 300.0, 368.0), (237, 300, 402), (284, 300, 368)] {
                let middle = (low + high) / 2, steam = CGMutablePath()
                steam.move(to: CGPoint(x: x, y: low))
                steam.addCurve(to: CGPoint(x: x, y: middle), control1: CGPoint(x: x - 20, y: low + 14), control2: CGPoint(x: x - 20, y: middle - 12))
                steam.addCurve(to: CGPoint(x: x, y: high), control1: CGPoint(x: x + 20, y: middle + 12), control2: CGPoint(x: x + 20, y: high - 14))
                fill(steam.copy(strokingWithWidth: 17, lineCap: .round, lineJoin: .round, miterLimit: 1), color(0xFFAA3B), color(0xF07818))
            }
            return true
        }
    }
}
