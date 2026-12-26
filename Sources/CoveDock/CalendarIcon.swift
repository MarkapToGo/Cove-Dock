import AppKit

/// Calendar shows today's date only in Apple's Dock. Here it is drawn onto the normal icon.
enum CalendarIcon {
    static let id = "com.apple.iCal"

    static func draw(on icon: NSImage, date: Date = .now, locale: Locale = .current) -> NSImage {
        let size = NSSize(width: 512, height: 512)
        guard let copy = icon.copy() as? NSImage else { return icon }
        copy.size = size
        guard let picture = copy.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return icon }
        // The dots disappear under the empty strip of the sheet beside them, pulled across. So the shading stays as it is.
        let dots = NSRect(x: 106, y: 100, width: 300, height: 236), scale = CGFloat(picture.width) / 512
        guard let strip = picture.cropping(to: CGRect(x: (dots.minX * scale).rounded(), y: (512 - dots.maxY) * scale, width: 1, height: dots.height * scale)) else { return icon }
        let isLight = (NSBitmapImageRep(cgImage: strip).colorAt(x: 0, y: strip.height / 2)?.usingColorSpace(.sRGB)?.brightnessComponent ?? 1) > 0.5
        var style = Date.FormatStyle(locale: locale)
        style = style.weekday(.abbreviated)
        let weekday = date.formatted(style).replacingOccurrences(of: ".", with: "").uppercased(with: locale)
        return NSImage(size: size, flipped: false) { all in
            copy.draw(in: all)
            NSImage(cgImage: strip, size: dots.size).draw(in: dots)
            func write(_ text: String, _ font: NSFont, _ color: NSColor, middle: CGFloat) {
                let line = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
                let size = line.size()
                line.draw(at: NSPoint(x: 256 - size.width / 2, y: middle - size.height / 2))
            }
            write(weekday, .systemFont(ofSize: 62, weight: .semibold), .white, middle: 401)
            write("\(Calendar.current.component(.day, from: date))", .systemFont(ofSize: 236, weight: .regular), isLight ? .black : .white, middle: 218)
            return true
        }
    }
}
