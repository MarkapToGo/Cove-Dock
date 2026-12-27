import AppKit
import SwiftUI

/// The rounded tile that Apple's icons have. macOS gives it to most apps, but not to icons of games or to own pictures.
enum IconShape {
    enum Kind { case fits, square, rounded, free }

    /// Where the tile is in an icon of 512 points.
    static let tile = NSRect(x: 50, y: 50, width: 412, height: 412)
    static var outline: CGPath { RoundedRectangle(cornerRadius: 94, style: .continuous).path(in: tile).cgPath }

    /// Which shape an icon has, and the part of it that can be seen, in points of 512.
    static func look(at icon: NSImage) -> (kind: Kind, part: NSRect)? {
        let side = 128, scale = 512 / CGFloat(side)
        guard let map = draw(side, { icon.draw(in: $0) }), let bytes = map.bitmapData else { return nil }
        // Counted from the bottom, as everything here. Shadows are fainter than half.
        func isSolid(_ x: Int, _ y: Int) -> Bool { bytes[(side - 1 - y) * map.bytesPerRow + x * 4 + 3] > 140 }
        var (left, right, bottom, top) = (side, -1, side, -1)
        for y in 0..<side { for x in 0..<side where isSolid(x, y) { (left, right, bottom, top) = (min(left, x), max(right, x), min(bottom, y), max(top, y)) } }
        guard right - left > 8, top - bottom > 8 else { return nil }
        let width = right - left, height = top - bottom
        /// From 0 to 1 within the part that can be seen.
        func at(_ x: Double, _ y: Double) -> Bool { isSolid(left + Int((Double(width) * x).rounded()), bottom + Int((Double(height) * y).rounded())) }
        let part = NSRect(x: CGFloat(left) * scale, y: CGFloat(bottom) * scale, width: CGFloat(width + 1) * scale, height: CGFloat(height + 1) * scale)
        let corners = [(0.03, 0.03), (0.97, 0.03), (0.03, 0.97), (0.97, 0.97)].filter { at($0.0, $0.1) }.count
        // A circle is already gone at a quarter of the way, a tile is not.
        let edges = [0.27, 0.5, 0.73].allSatisfy { at($0, 0.03) && at($0, 0.97) && at(0.03, $0) && at(0.97, $0) }
        guard edges, abs(width - height) <= side / 16 else { return (.free, part) }
        if corners == 4 { return (.square, part) }
        guard corners == 0, [(0.12, 0.12), (0.88, 0.12), (0.12, 0.88), (0.88, 0.88)].allSatisfy({ at($0.0, $0.1) }) else { return (.free, part) }
        let isInPlace = abs(part.minX - tile.minX) < 12 && abs(part.maxX - tile.maxX) < 12 && abs(part.minY - tile.minY) < 12 && abs(part.maxY - tile.maxY) < 12
        return (isInPlace ? .fits : .rounded, part)
    }

    /// Square icons lose their corners, others get a tile behind them. What fits already is given back unchanged.
    static func fit(_ icon: NSImage, isDark: Bool) -> NSImage {
        guard let (kind, part) = look(at: icon), kind != .fits else { return icon }
        let picture = draw(512) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            context.interpolationQuality = .high
            // The whole icon, moved and scaled so that the visible part lands in `area`.
            @MainActor func put(_ part: NSRect, in area: NSRect, fills: Bool) {
                let new = place(part.size, in: area, fills: fills), scale = new.width / part.width
                icon.draw(in: NSRect(x: new.minX - part.minX * scale, y: new.minY - part.minY * scale, width: 512 * scale, height: 512 * scale))
            }
            context.addPath(outline)
            context.clip()
            if kind == .free {
                let colors = isDark ? [NSColor(white: 0.23, alpha: 1), NSColor(white: 0.1, alpha: 1)] : [NSColor(white: 1, alpha: 1), NSColor(white: 0.9, alpha: 1)]
                NSGradient(colors: colors)?.draw(in: tile, angle: -90)
                put(part, in: tile.insetBy(dx: 52, dy: 52), fills: false)
            } else {
                // A little larger, so that nothing shows through at the edge.
                put(part.insetBy(dx: 4, dy: 4), in: tile, fills: true)
            }
        }
        guard let picture else { return icon }
        let new = NSImage(size: NSSize(width: 512, height: 512))
        new.addRepresentation(picture)
        return new
    }

    static func place(_ size: NSSize, in area: NSRect, fills: Bool) -> NSRect {
        let x = area.width / size.width, y = area.height / size.height, scale = fills ? max(x, y) : min(x, y)
        return NSRect(x: area.midX - size.width * scale / 2, y: area.midY - size.height * scale / 2, width: size.width * scale, height: size.height * scale)
    }

    static func draw(_ side: Int, _ body: (NSRect) -> Void) -> NSBitmapImageRep? {
        guard let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.retagging(with: .sRGB) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
        body(NSRect(x: 0, y: 0, width: side, height: side))
        return picture
    }
}
