import AppKit

/// Clock shows the time only in Apple's Dock. Here it is put together from the same parts: an empty face and three hands.
@MainActor enum ClockIcon {
    static let id = "com.apple.clock"

    /// Empty if this macOS keeps them somewhere else. Then the icon stays as it is.
    private static let pictures = Bundle(path: "/System/Applications/Clock.app/Contents/PlugIns/ClockDockTile.docktileplugin")
    /// The part of an icon that is not the empty space around it.
    private static let part: CGFloat = 824 / 1024
    static let hasFace = pictures?.image(forResource: "ClockFace") != nil

    /// Dark, light, or nothing for clear and tinted icons, which have no such pictures.
    static var isDark: Bool? { hasFace && OpenApps.iconsAreColored ? OpenApps.iconsAreDark : nil }

    /// Hours, minutes and seconds, pointing to 12 from the middle of a face that is 1024 wide. Measured on Apple's pictures:
    /// loading those would take 6 MB, and shapes are sharp in every size.
    private static let shapes: [CGPath] = {
        func bar(_ half: CGFloat, from low: CGFloat, to high: CGFloat) -> CGPath {
            CGPath(roundedRect: CGRect(x: -half, y: low, width: half * 2, height: high - low), cornerWidth: half, cornerHeight: half, transform: nil)
        }
        func ring(_ radius: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2), transform: nil) }
        func thick(to end: CGFloat) -> CGPath { bar(22, from: 59, to: end).union(bar(12, from: 0, to: 90)).union(ring(32)).subtracting(ring(10)) }
        return [thick(to: 262), thick(to: 402), bar(10, from: -69, to: 401).union(ring(20)).subtracting(ring(10))]
    }()

    /// The icon without its painted hands. Its edge and shadow stay.
    static func face(on icon: NSImage, isDark: Bool) -> NSImage? {
        guard let face = pictures?.image(forResource: "ClockFace"), let icon = icon.copy() as? NSImage else { return nil }
        let size = NSSize(width: 512, height: 512)
        icon.size = size
        return NSImage(size: size, flipped: false) { all in
            icon.draw(in: all)
            let sheet = all.insetBy(dx: all.width * (1 - part) / 2, dy: all.height * (1 - part) / 2)
            NSBezierPath(roundedRect: sheet.insetBy(dx: 5, dy: 5), xRadius: 110, yRadius: 110).addClip()
            NSAppearance(named: isDark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance { face.draw(in: sheet) }
            face.recache()
            return true
        }
    }

    /// How far the hands are turned, clockwise, in parts of a full turn. The second hand ticks, as in Apple's Dock.
    static func turns(at date: Date, in calendar: Calendar = .autoupdatingCurrent) -> [Double] {
        let time = calendar.dateComponents([.hour, .minute, .second], from: date)
        let second = Double(time.second ?? 0) / 60, minute = (Double(time.minute ?? 0) + second) / 60
        return [(Double((time.hour ?? 0) % 12) + minute) / 12, minute, second]
    }

    /// Lies over the icon and is scaled with it.
    @MainActor final class Hands {
        let layer = CALayer()
        private let hands = ClockIcon.shapes.map { shape in
            let hand = CAShapeLayer()
            hand.path = shape
            return hand
        }
        var isDark = false { didSet { color() } }
        var turned: [CGAffineTransform] { hands.map { $0.affineTransform() } }

        init() {
            for hand in hands { layer.addSublayer(hand) }
            color()
        }

        private func color() {
            for hand in hands { hand.fillColor = CGColor(gray: isDark ? 1 : 0, alpha: 1) }
            hands.last?.fillColor = CGColor(srgbRed: 1, green: 0.475, blue: 0, alpha: 1)
        }

        func show(_ date: Date) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (hand, turn) in zip(hands, ClockIcon.turns(at: date)) { hand.setAffineTransform(CGAffineTransform(rotationAngle: -turn * 2 * .pi)) }
            CATransaction.commit()
        }

        func place(in icon: CGSize) {
            let scale = icon.width * ClockIcon.part / 1024
            layer.position = CGPoint(x: icon.width / 2, y: icon.height / 2)
            layer.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        }
    }
}
