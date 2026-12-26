import AppKit

/// The glass of Apple's Dock. macOS offers it to nobody else, so this is its clear glass with the colours, the blur
/// and the bent edge measured on Apple's Dock: equal to one step of 255 on nine backgrounds, in dark and light mode.
/// If a later macOS builds its glass differently, the clear glass simply stays as it is.
final class DockGlass: NSGlassEffectView {
    private static let name = "glassBackground", key = "filters.glassBackground."
    private weak var found: CALayer?
    private let isRim: Bool, isLabel: Bool
    /// Without bent edges, for a glass from which only a piece is shown.
    var isFlat = false
    /// Glass of the same group sees the same picture of what lies behind, and not each other. The rim needs to see the bar.
    var group: String?

    /// The rim is a second glass, brighter and more colourful. Only a thin line of it shows, at the upper and lower edge.
    /// The name above an icon has the normal glass, only a little brighter in the dark.
    init(isRim: Bool = false, isLabel: Bool = false) {
        self.isRim = isRim
        self.isLabel = isLabel
        super.init(frame: .zero)
        style = isLabel ? .regular : .clear
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private var isDark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        // The other style may bring layers of its own.
        found = nil
    }

    /// The colours of a glass: how bright white and black come out, how colourful it is, its brightest value, and white laid over it.
    private struct Look {
        var white, black, saturation, brightest: Double
        var veil: Double? = nil
    }

    /// Measured on Apple's Dock, on nine backgrounds.
    private var look: Look? {
        switch (isLabel, isRim, isDark) {
        case (true, _, true): Look(white: 1.125, black: 0.12, saturation: 1.3, brightest: 0.59)
        // In light mode macOS already draws the name as Apple's Dock does.
        case (true, _, false): nil
        case (_, true, true): Look(white: 0.948, black: 0.091, saturation: 1.636, brightest: 0.998, veil: 0.225)
        case (_, true, false): Look(white: 1.16, black: 0.255, saturation: 1.8, brightest: 1.2, veil: 0.034)
        case (_, false, true): Look(white: 0.9, black: 0.008, saturation: 1.27, brightest: 0.752, veil: 0.04)
        case (_, false, false): Look(white: 0.901, black: 0.135, saturation: 1.276, brightest: 0.994, veil: 0.017)
        }
    }

    /// macOS sets its own values again when the size changes, so this is asked with every picture. It is quick when nothing changed.
    func tune() {
        guard let look, let layer = found ?? layer.flatMap(search) else { return }
        found = layer
        if let group, layer.className == "CABackdropLayer", layer.value(forKey: "groupName") as? String != group { layer.setValue(group, forKey: "groupName") }
        let height = bounds.height
        // macOS always sets all of its values together, so two of them tell whether it did.
        func now(_ name: String) -> Double? { layer.value(forKeyPath: Self.key + name) as? Double }
        let bend = isFlat ? 0 : -0.38 * height
        if let black = now("inputFaceColorMatrixBlack"), abs(black - look.black) < 0.001, isLabel && !isFlat || abs((now("inputInnerRefractionAmount") ?? bend) - bend) < 0.001 { return }
        var values = [
            ("inputFaceColorMatrixWhite", look.white), ("inputFaceColorMatrixBlack", look.black), ("inputFaceColorMatrixSaturation", look.saturation),
            ("inputFaceColorMatrixMaxLuma", look.brightest), ("inputFaceColorMatrixMaxLumaSDR", look.brightest),
        ]
        if isFlat {
            values += [("inputInnerRefractionAmount", bend), ("inputBlurRadius", 2)]
        } else if !isLabel {
            values += [("inputBlurRadius", 1), ("inputInnerRefractionAmount", bend), ("inputInnerRefractionHeight", 0.2 * height)]
        }
        for (name, value) in values {
            guard let now = layer.value(forKeyPath: Self.key + name) as? Double, abs(now - value) > 0.001 else { continue }
            layer.setValue(value, forKeyPath: Self.key + name)
            if let veil = look.veil { layer.setValue(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: veil), forKeyPath: Self.key + "inputFaceColorMatrixFillColor") }
        }
    }

    /// For the tests.
    var isTuned: Bool { (found?.value(forKeyPath: Self.key + "inputFaceColorMatrixWhite") as? Double).map { abs($0 - (look?.white ?? $0)) < 0.001 } ?? false }

    /// Only a layer whose filter knows all the values that are set here.
    private func search(_ layer: CALayer) -> CALayer? {
        for case let filter as NSObject in layer.filters ?? [] where filter.responds(to: Selector(("inputKeys"))) {
            guard filter.value(forKey: "name") as? String == Self.name, let keys = filter.value(forKey: "inputKeys") as? [String] else { continue }
            let needed = ["inputFaceColorMatrixWhite", "inputFaceColorMatrixMaxLumaSDR", "inputFaceColorMatrixFillColor", "inputBlurRadius", "inputInnerRefractionAmount"]
            return needed.allSatisfy(keys.contains) ? layer : nil
        }
        for sublayer in layer.sublayers ?? [] { if let layer = search(sublayer) { return layer } }
        return nil
    }
}

extension NSView {
    /// Moves the view without telling AppKit, which would lay out everything in it again, and glass is slow at that.
    /// Only for views that nobody clicks and that get their place anew with every picture.
    func shift(to frame: NSRect) {
        guard let layer, layer.frame != frame else { return }
        layer.frame = frame
    }
}

/// The bar under the icons, with its rim. While icons grow, its width changes with every picture, and macOS would build its
/// glass anew each time. So it consists of two halves that are longer than needed and only move. They meet in the middle,
/// where glass is even. The rim shows only its upper and lower line, so it may be too long as well.
final class DockBar: NSView {
    private let halves = [DockGlass(), DockGlass()], holders = [NSView(), NSView()]
    private let rim = DockGlass(isRim: true), rimHolder = NSView(), rimMask = RimMask()
    private var radius: CGFloat = 0
    private(set) var bar = NSRect.zero
    var isTuned: Bool { halves.allSatisfy(\.isTuned) }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        let group = "CoveDock.\(ObjectIdentifier(self).hashValue)"
        for (holder, half) in zip(holders, halves) {
            half.group = group
            holder.wantsLayer = true
            holder.clipsToBounds = true
            holder.addSubview(half)
            addSubview(holder)
        }
        rimHolder.wantsLayer = true
        rimHolder.layer?.mask = rimMask.layer
        rimHolder.addSubview(rim)
        addSubview(rimHolder)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func place(_ bar: NSRect, radius: CGFloat, isUpright: Bool) {
        if self.radius != radius {
            self.radius = radius
            for glass in halves + [rim] { glass.cornerRadius = radius }
        }
        self.bar = bar
        let length = isUpright ? bar.height : bar.width, across = isUpright ? bar.width : bar.height, middle = (length / 2).rounded()
        func rect(_ start: CGFloat, _ size: CGFloat) -> NSRect {
            isUpright ? NSRect(x: 0, y: start, width: across, height: size) : NSRect(x: start, y: 0, width: size, height: across)
        }
        func put(_ glass: NSView, _ start: CGFloat, _ size: CGFloat) {
            if glass.frame.size != rect(0, size).size { glass.frame = rect(0, size) }
            glass.shift(to: rect(start, size))
        }
        // The far end of each half stays well behind the middle, because the light bends at the ends.
        let long = ((middle + 2 * radius + 20) / 150).rounded(.up) * 150
        holders[0].shift(to: rect(0, middle).offsetBy(dx: bar.minX, dy: bar.minY))
        holders[1].shift(to: rect(middle, length - middle).offsetBy(dx: bar.minX, dy: bar.minY))
        put(halves[0], 0, long)
        put(halves[1], length - middle - long, long)
        rimHolder.shift(to: bar)
        let over = (length / 300).rounded(.up) * 300 + 100
        put(rim, (length - over) / 2, over)
        rimMask.fit(bar.size, radius: radius, isUpright: isUpright)
        for glass in halves { glass.tune() }
        rim.tune()
    }
}

/// Where the rim shows: strongest on the first point, gone after five, and nothing on the straight parts of the two ends.
final class RimMask {
    let layer = CALayer()
    private var drawn: (CGFloat, CGFloat, Bool)?

    /// Drawn once for each shape of the Dock. The middle is stretched, so growing costs nothing.
    func fit(_ size: NSSize, radius: CGFloat, isUpright: Bool) {
        layer.frame = NSRect(origin: .zero, size: size)
        let across = isUpright ? size.width : size.height
        guard drawn == nil || drawn! != (across, radius, isUpright), across > 0 else { return }
        drawn = (across, radius, isUpright)
        let along = 2 * radius + 4, small = isUpright ? NSSize(width: across, height: along) : NSSize(width: along, height: across)
        layer.contentsScale = 2
        layer.contents = NSImage(size: small, flipped: false) { all in
            for (step, strength) in [1, 0.22, 0.13, 0.06, 0.03].enumerated() {
                let inset = CGFloat(step) + 0.5, path = NSBezierPath(roundedRect: all.insetBy(dx: inset, dy: inset), xRadius: radius - inset, yRadius: radius - inset)
                NSColor(white: 0, alpha: strength).setStroke()
                path.lineWidth = 1
                path.stroke()
            }
            // Around the corners it fades out.
            let fade = NSGradient(colors: [.clear, .black, .black, .clear], atLocations: [0.08, 0.42, 0.58, 0.92], colorSpace: .sRGB)
            NSGraphicsContext.current?.compositingOperation = .destinationIn
            fade?.draw(in: all, angle: isUpright ? 90 : 0)
            return true
        }.layerContents(forContentsScale: 2)
        let middle = CGFloat(0.5) - 1 / along
        layer.contentsCenter = isUpright ? CGRect(x: 0, y: middle, width: 1, height: 2 / along) : CGRect(x: middle, y: 0, width: 2 / along, height: 1)
    }
}
