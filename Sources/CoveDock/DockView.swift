import AppKit
import DockCore
import QuartzCore

/// Draws one Dock. It only works while something moves; at rest it does nothing at all.
final class DockView: NSView {
    private final class Tile {
        let entry: DockEntry
        let icon = CALayer(), dot = CALayer()
        var isStarting = false, jump: CFTimeInterval?, lastTurn: Double?
        init(_ entry: DockEntry) { self.entry = entry }
    }

    private let layout: DockLayout
    private let glass = NSGlassEffectView(), label = NSGlassEffectView(), labelText = NSTextField(labelWithString: "")
    private let icons = NSView()
    private var tiles: [Tile] = []
    private(set) var places: [DockLayout.Place] = []
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    /// Both go smoothly from 0 to 1: how far the Dock is out, and how far the icons have grown.
    private var out: CGFloat = 0, strength: CGFloat = 0
    /// Kept while the icons shrink again after the pointer has left.
    private var lastPointer: CGFloat = 0
    private var pressed: Int?, dropping: Int?, menuTile: Int?

    var onHidden: () -> Void = {}
    var onClick: (DockEntry) -> Void = { OpenApps.shared.click($0) }
    var isShown = false { didSet { if isShown != oldValue { move() } } }
    var pointer: NSPoint? { didSet { if pointer != oldValue { if let pointer { lastPointer = pointer.x - bounds.midX }; move() } } }
    var isBusy: Bool { menuTile != nil || pressed != nil || dropping != nil }

    /// The Dock floats a little above the edge, as Apple's does.
    private let margin: CGFloat = 6

    init(frame: NSRect, layout: DockLayout) {
        self.layout = layout
        super.init(frame: frame)
        wantsLayer = true
        glass.cornerRadius = layout.radius
        labelText.font = .systemFont(ofSize: 13)
        labelText.alignment = .center
        let middle = NSView()
        labelText.translatesAutoresizingMaskIntoConstraints = false
        middle.addSubview(labelText)
        NSLayoutConstraint.activate([labelText.centerXAnchor.constraint(equalTo: middle.centerXAnchor), labelText.centerYAnchor.constraint(equalTo: middle.centerYAnchor)])
        label.contentView = middle
        label.isHidden = true
        icons.wantsLayer = true
        icons.frame = bounds
        for view in [glass, icons, label] { addSubview(view) }
        registerForDraggedTypes([.fileURL])
        setAccessibilityElement(true)
        setAccessibilityRole(.toolbar)
        setAccessibilityLabel(text("Dock of Cove"))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private var slots: [DockLayout.Slot] { tiles.map { $0.entry.isSeparator ? .separator : .icon } }
    var restingLength: CGFloat { layout.resting(slots).reduce(0) { $0 + $1.length } + 2 * layout.padding }

    // MARK: Contents

    func refresh() { show(OpenApps.shared.entries) }

    func show(_ entries: [DockEntry]) {
        let apps = OpenApps.shared
        if entries != tiles.map(\.entry) {
            let old = Dictionary(tiles.map { ($0.entry, $0) }) { first, _ in first }
            let new = entries.map { old[$0] ?? make($0) }
            let stay = Set(entries)
            for tile in tiles where !stay.contains(tile.entry) { for layer in [tile.icon, tile.dot] { layer.removeFromSuperlayer() } }
            tiles = new
            pressed = nil
            dropping = nil
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for tile in tiles {
            tile.dot.isHidden = !apps.isOpen(tile.entry)
            if tile.entry == .trash { tile.icon.contents = apps.icon(of: .trash)?.layerContents(forContentsScale: 2) }
            if case .app(let app) = tile.entry {
                tile.isStarting = apps.starting.contains(app.id)
                if tile.isStarting, tile.jump == nil { tile.jump = CACurrentMediaTime() }
            }
        }
        CATransaction.commit()
        move()
    }

    private func make(_ entry: DockEntry) -> Tile {
        let tile = Tile(entry)
        tile.dot.actions = ["hidden": NSNull()]
        if entry.isSeparator {
            tile.icon.backgroundColor = NSColor(white: 1, alpha: 0.28).cgColor
        } else {
            let image = OpenApps.shared.icon(of: entry)
            // Large enough for the grown icon, so that it stays sharp.
            image?.size = NSSize(width: layout.largest, height: layout.largest)
            tile.icon.contents = image?.layerContents(forContentsScale: 2)
            tile.icon.contentsGravity = .resizeAspect
            tile.icon.minificationFilter = .trilinear
        }
        tile.dot.backgroundColor = NSColor(white: 1, alpha: 0.85).cgColor
        tile.dot.cornerRadius = 2
        icons.layer?.addSublayer(tile.icon)
        icons.layer?.addSublayer(tile.dot)
        return tile
    }

    // MARK: Movement

    private func move() {
        guard link == nil else { return }
        last = CACurrentMediaTime()
        let link = displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() { link?.invalidate(); link = nil }

    @objc private func step(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        advance(by: min(now - last, 0.05), at: now)
        last = now
    }

    func advance(by time: Double, at now: CFTimeInterval) {
        let isCalm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        func approach(_ value: inout CGFloat, _ goal: CGFloat, _ speed: Double) {
            value += (goal - value) * (isCalm ? 1 : 1 - exp(-time * speed))
            if abs(goal - value) < 0.002 { value = goal }
        }
        let grown: CGFloat = pointer != nil || menuTile != nil ? 1 : 0
        approach(&out, isShown ? 1 : 0, 16)
        approach(&strength, grown, 18)
        let isJumping = draw(now, isCalm)
        if out == (isShown ? 1 : 0), strength == grown, !isJumping {
            stop()
            if !isShown { onHidden() }
        }
    }

    /// True while an icon still jumps.
    private func draw(_ now: CFTimeInterval, _ isCalm: Bool) -> Bool {
        places = layout.places(slots, pointer: lastPointer, strength: strength)
        guard let first = places.first, let end = places.last else { return false }
        let bottom = margin - (1 - out) * (layout.thickness + margin + 4)
        var isJumping = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glass.frame = NSRect(x: bounds.midX + first.start - layout.padding, y: bottom, width: end.end - first.start + 2 * layout.padding, height: layout.thickness)
        for (index, (tile, place)) in zip(tiles, places).enumerated() {
            let middle = bounds.midX + place.middle
            if tile.entry.isSeparator {
                tile.icon.frame = NSRect(x: middle - 0.5, y: bottom + layout.padding + layout.tile * 0.1, width: 1, height: layout.tile * 0.8)
                continue
            }
            var lift: CGFloat = 0
            if let start = tile.jump {
                // One jump takes 0.7 seconds. The last one is always finished, so nothing drops out of the air.
                let turns = (now - start) / 0.7
                if !tile.isStarting, tile.lastTurn == nil { tile.lastTurn = turns.rounded(.up) }
                if isCalm || turns >= tile.lastTurn ?? .infinity {
                    tile.jump = nil
                    tile.lastTurn = nil
                } else {
                    lift = abs(sin(turns * .pi)) * layout.tile * 0.5
                    isJumping = true
                }
            }
            tile.icon.frame = NSRect(x: middle - place.size / 2, y: bottom + layout.padding + lift, width: place.size, height: place.size)
            // Darker while pressed or while files are held over it.
            let isDark = index == pressed || index == dropping || index == menuTile
            tile.icon.opacity = isDark ? 0.6 : 1
            tile.dot.frame = NSRect(x: middle - 2, y: bottom + (layout.padding - 4) / 2, width: 4, height: 4)
        }
        CATransaction.commit()
        placeLabel(bottom)
        return isJumping
    }

    private func placeLabel(_ bottom: CGFloat) {
        guard let pointer, menuTile == nil, out > 0.6, let index = index(at: pointer), !tiles[index].entry.isSeparator else { label.isHidden = true; return }
        let name = OpenApps.shared.name(of: tiles[index].entry)
        if labelText.stringValue != name { labelText.stringValue = name }
        let size = labelText.intrinsicContentSize
        let width = size.width + 24, middle = bounds.midX + places[index].middle
        label.frame = NSRect(x: min(max(middle - width / 2, 4), bounds.width - width - 4), y: bottom + layout.padding + places[index].size + 18, width: width, height: size.height + 10)
        label.cornerRadius = label.frame.height / 2
        label.isHidden = false
    }

    // MARK: Pointer

    /// Also between the Dock and the edge of the screen, and on icons that have grown out of it.
    func contains(_ point: NSPoint) -> Bool {
        if point.y <= glass.frame.maxY, point.x >= glass.frame.minX, point.x <= glass.frame.maxX { return point.y >= 0 }
        guard let index = index(at: point) else { return false }
        return point.y <= glass.frame.minY + layout.padding + places[index].size
    }

    private func index(at point: NSPoint) -> Int? {
        let x = point.x - bounds.midX
        return places.firstIndex { x >= $0.start && x < $0.end }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let index = index(at: point), !tiles[index].entry.isSeparator else { return }
        if event.modifierFlags.contains(.control) { return showMenu(index, event) }
        pressed = index
        move()
    }

    override func mouseUp(with event: NSEvent) {
        guard let index = pressed else { return }
        pressed = nil
        move()
        let point = convert(event.locationInWindow, from: nil)
        if contains(point), self.index(at: point) == index { onClick(tiles[index].entry) }
    }

    override func rightMouseDown(with event: NSEvent) {
        if let index = index(at: convert(event.locationInWindow, from: nil)), !tiles[index].entry.isSeparator { showMenu(index, event) }
    }

    private func showMenu(_ index: Int, _ event: NSEvent) {
        menuTile = index
        move()
        let entry = tiles[index].entry
        let menu = TileMenu.make(entry)
        let place = places[index]
        // Menus hang down from their point, so it starts as high above the icon as the menu is tall.
        menu.popUp(positioning: nil, at: NSPoint(x: bounds.midX + place.middle - menu.size.width / 2, y: margin + layout.padding + place.size + 10 + menu.size.height), in: self)
        menuTile = nil
        pointer = nil
        move()
    }

    // MARK: Files held over an app open in it

    private func app(at info: any NSDraggingInfo) -> (Int, DockApp)? {
        guard let index = index(at: convert(info.draggingLocation, from: nil)), case .app(let app) = tiles[index].entry else { return nil }
        return (index, app)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let target = app(at: sender)
        if dropping != target?.0 { dropping = target?.0; move() }
        return target == nil ? [] : sender.draggingSourceOperationMask.contains(.generic) ? .generic : .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { dropping = nil; move() }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        defer { dropping = nil; move() }
        guard let (_, app) = app(at: sender), let files = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty else { return false }
        OpenApps.shared.open(files, with: app)
        return true
    }
}
