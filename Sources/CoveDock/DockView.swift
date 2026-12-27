import AppKit
import Carbon.HIToolbox
import DockCore
import QuartzCore

/// Draws one Dock and takes its clicks. It only works while something moves; at rest it does nothing at all.
///
/// Places are counted along the Dock, from its middle, and away from the edge of the screen. So the same code
/// draws it at the bottom, on the left and on the right.
final class DockView: NSView {
    final class Tile {
        var entry: DockEntry
        let icon = CALayer(), dot = CALayer(), badge = CALayer(), number = CATextLayer(), corner = CALayer(), bar = CALayer(), done = CALayer()
        /// How far a download into this folder is.
        var progress: Double?
        var isStarting = false, isAsking = false, jump: CFTimeInterval?, lastTurn: Double?
        /// 0 to 1 while it appears or leaves, and how far it still is from its new place.
        var presence: CGFloat = 1, isLeaving = false, offset: CGFloat = 0
        /// The picture of a shrunk window.
        var picture: NSImage?
        /// The time on Clock.
        var hands: ClockIcon.Hands?
        init(_ entry: DockEntry) { self.entry = entry }
        var layers: [CALayer] { [icon, dot, badge, bar] }
    }

    private enum Grip {
        case press(Tile, NSPoint)
        /// Where the icon was taken hold of, seen from its middle.
        case move(Tile, isOut: Bool)
        case resize(from: NSPoint, tile: CGFloat)
    }

    private(set) var side: DockSide
    private var chosen: DockLayout, layout: DockLayout
    private let glass = DockBar(), label = DockLabel()
    let icons = NSView()
    private(set) var tiles: [Tile] = []
    private(set) var places: [DockLayout.Place] = []
    private var link: CADisplayLink?
    /// Nothing moves any more, and for how many pictures.
    private var isStill = false, calm = 0
    private var last: CFTimeInterval = 0
    /// Both go smoothly from 0 to 1: how far the Dock is out, and how far the icons have grown.
    private var slide: CGFloat = 0, growth: CGFloat = 0
    private var out: CGFloat { slide * slide * (3 - 2 * slide) }
    private var strength: CGFloat { growth * growth * (3 - 2 * growth) * seen }
    /// How far it slides away, and which part of it can be seen. In Apple's Dock the icons grow and the name appears exactly as much as that.
    private var way: CGFloat { layout.thickness + margin + 80 }
    private var seen: CGFloat { max(0, 1 - (1 - out) * way / (layout.thickness + margin + 9)) }
    /// Where the pointer left it, because a Dock that slides away keeps its shape until it is gone.
    private var trail: NSPoint?
    /// Kept while the icons shrink again after the pointer has left.
    private var lastPointer: CGFloat = 0
    private var grip: Grip?, holding: Task<Void, Never>?
    private var dropTile: Tile? { didSet { if dropTile !== oldValue { spring() } } }
    private var springing: Task<Void, Never>?
    private var guest: Tile?, menuTile: Tile?
    private var waiting: [DockEntry]?

    var onHidden: () -> Void = {}
    var onClick: (DockEntry, NSEvent.ModifierFlags, NSRect) -> Void = { _, _, _ in }
    var onForceClick: (NSRunningApplication) -> Void = { _ in }
    var onChange: (_ moved: DockEntry, _ entries: [DockEntry], _ isRemoved: Bool) -> Void = { _, _, _ in }
    var onDrop: ([URL], DockEntry, NSDragOperation) -> Void = { _, _, _ in }
    var onSpring: (DockEntry) -> Void = { _ in }
    /// The icon under the pointer, or nil while something else goes on.
    var onHover: (DockEntry?, NSRect) -> Void = { _, _ in }
    private var hovered: DockEntry?
    private var named: (entry: DockEntry, name: String)?
    var isShown = false {
        didSet {
            guard isShown != oldValue else { return }
            trail = isShown ? nil : pointer
            runClock()
            move()
        }
    }
    /// Nothing glides. Left empty, it is what the user chose for the whole Mac.
    var isCalm: Bool?
    /// Whether the icons grow under the pointer.
    var grows = true { didSet { if grows != oldValue { move() } } }
    /// An open folder keeps its Dock on screen.
    var isHeld = false
    var pointer: NSPoint? { didSet { if pointer != oldValue { if let pointer { lastPointer = along(pointer) }; move() } } }
    private var isResizeCursor = false
    var isBusy: Bool { hasKeys || menuTile != nil || grip != nil || dropTile != nil || guest != nil || isHeld }

    /// The Dock floats a little above the edge, as Apple's does.
    let margin: CGFloat = 5

    init(frame: NSRect, layout: DockLayout, side: DockSide = .bottom) {
        self.layout = layout
        self.side = side
        chosen = layout
        super.init(frame: frame)
        wantsLayer = true
        icons.wantsLayer = true
        // The name lies behind the icons, or its glass would take on their colours.
        for view in [glass, label, icons] { addSubview(view) }
        label.isHidden = true
        registerForDraggedTypes([.fileURL])
        setAccessibilityElement(true)
        setAccessibilityRole(.toolbar)
        setAccessibilityLabel(text("Dock of Cove"))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func apply(_ layout: DockLayout, side: DockSide) {
        guard layout != chosen || side != self.side else { return }
        self.side = side
        chosen = layout
        fit()
        for tile in tiles { if !tile.entry.isSeparator { drawIcon(tile) }; dress(tile) }
        move()
    }

    // MARK: Along the Dock and away from the edge

    private var length: CGFloat { side == .bottom ? bounds.width : bounds.height }
    private func along(_ point: NSPoint) -> CGFloat { side == .bottom ? point.x - bounds.midX : bounds.midY - point.y }
    private func away(_ point: NSPoint) -> CGFloat { switch side { case .bottom: point.y; case .left: point.x; case .right: bounds.width - point.x } }

    private func rect(middle: CGFloat, away: CGFloat, length: CGFloat, height: CGFloat) -> NSRect {
        switch side {
        case .bottom: NSRect(x: bounds.midX + middle - length / 2, y: away, width: length, height: height)
        case .left: NSRect(x: away, y: bounds.midY - middle - length / 2, width: height, height: length)
        case .right: NSRect(x: bounds.width - away - height, y: bounds.midY - middle - length / 2, width: height, height: length)
        }
    }

    private var slots: [DockLayout.Slot] { tiles.map { $0.entry.isSeparator ? .separator : .icon } }
    private var presence: [CGFloat] { tiles.map(\.presence) }
    var restingLength: CGFloat { layout.length(of: slots) }

    private func fit() { layout = chosen.fitting(tiles.filter { !$0.isLeaving }.map { $0.entry.isSeparator ? .separator : .icon }, in: length) }

    /// The largest icons with which everything still fits on this screen.
    private var most: CGFloat { DockLayout(tile: Choices.sizes.upperBound, largest: Choices.sizes.upperBound).fitting(tiles.filter { !$0.isLeaving }.map { $0.entry.isSeparator ? .separator : .icon }, in: length).tile }

    // MARK: Contents

    func refresh() { show(OpenApps.shared.entries); showProgress() }

    func show(_ entries: [DockEntry]) {
        // Nothing changes places under the hand of the user.
        if case .move = grip { waiting = entries; return }
        if guest != nil { waiting = entries; return }
        let isFirst = tiles.isEmpty
        if entries != tiles.filter({ !$0.isLeaving }).map(\.entry) {
            let old = tiles, before = restingMiddles()
            // The same thing can be here twice: still shrinking away, and already dragged in again. The new one stays.
            var known = Dictionary(old.map { ($0.entry, $0) }) { first, second in first.isLeaving ? second : first }
            var new = entries.map { entry in
                let tile = known.removeValue(forKey: entry) ?? make(entry, presence: isFirst ? 1 : 0)
                tile.entry = entry
                tile.isLeaving = false
                return tile
            }
            // Those that go shrink where they were.
            let kept = Set(new.map(ObjectIdentifier.init))
            for (index, tile) in old.enumerated() where !kept.contains(ObjectIdentifier(tile)) { tile.isLeaving = true; new.insert(tile, at: min(index, new.count)) }
            tiles = new
            fit()
            slide(from: before)
        } else {
            // A window can have another title although it is the same.
            for (tile, entry) in zip(tiles.filter { !$0.isLeaving }, entries) { tile.entry = entry }
            if case .window = named?.entry { named = nil }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for tile in tiles { dress(tile) }
        CATransaction.commit()
        // Something came or went, so the selected icon is somewhere else now.
        if hasKeys { select(selected.flatMap { $0.isLeaving ? nil : $0 } ?? tiles.first { !$0.isLeaving && !$0.entry.isSeparator }) }
        move()
    }

    /// What can change while the icon stays: dot, number, jumping, picture.
    private func dress(_ tile: Tile) {
        let apps = OpenApps.shared
        tile.dot.isHidden = !Choices.isOn(Choices.dotsKey) || !apps.isOpen(tile.entry)
        switch tile.entry {
        case .trash, .folder, .drive: drawIcon(tile)
        case .window(let window):
            if let picture = Windows.shared.pictures[window.id] {
                if tile.picture !== picture { tile.picture = picture; tile.icon.contents = picture.layerContents(forContentsScale: 1) }
                tile.corner.contents = apps.picture(of: tile.entry, size: 64)
                tile.corner.isHidden = false
            }
        case .app(let app):
            let isStarting = apps.starting.contains(app.id), isAsking = Signals.shared.asking.contains(app.id)
            if isStarting || isAsking && !tile.isAsking, tile.jump == nil, Choices.isOn(Choices.jumpsKey) || isAsking { tile.jump = CACurrentMediaTime(); tile.lastTurn = isStarting ? nil : 3 }
            tile.isStarting = isStarting
            tile.isAsking = isAsking
            let number = Signals.shared.badges[app.id]
            tile.badge.isHidden = number == nil
            tile.number.string = number ?? ""
            // Only drawn again if the app was changed.
            drawIcon(tile)
        case .separator: break
        }
    }

    private func make(_ entry: DockEntry, presence: CGFloat) -> Tile {
        let tile = Tile(entry)
        tile.presence = presence
        if !entry.isSeparator {
            drawIcon(tile)
            tile.icon.contentsGravity = .resizeAspect
            tile.icon.minificationFilter = .trilinear
        }
        color(tile)
        tile.badge.backgroundColor = CGColor(srgbRed: 0.94, green: 0.25, blue: 0.19, alpha: 1)
        tile.badge.shadowOpacity = 0.2
        tile.badge.shadowRadius = 1
        tile.badge.shadowOffset = .zero
        tile.badge.isHidden = true
        tile.number.foregroundColor = .white
        tile.number.alignmentMode = .center
        tile.number.contentsScale = 2
        tile.number.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        tile.badge.addSublayer(tile.number)
        tile.bar.backgroundColor = CGColor(gray: 0.1, alpha: 0.7)
        tile.bar.borderColor = CGColor(gray: 1, alpha: 0.85)
        tile.bar.borderWidth = 1
        tile.bar.isHidden = true
        tile.done.backgroundColor = CGColor(gray: 1, alpha: 1)
        tile.bar.addSublayer(tile.done)
        tile.corner.contentsGravity = .resizeAspect
        tile.corner.isHidden = true
        tile.icon.addSublayer(tile.corner)
        for layer in tile.layers { icons.layer?.addSublayer(layer) }
        return tile
    }

    /// Dots and lines make the dark glass lighter instead of covering it, and the light glass darker.
    private func color(_ tile: Tile) {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        for (layer, light, dark) in [(tile.dot, 0.443, 0.52), (tile.icon, 0.224, 0.26)] where layer === tile.dot || tile.entry.isSeparator {
            layer.backgroundColor = isDark ? CGColor(gray: 1, alpha: light) : CGColor(gray: 0, alpha: dark)
            layer.compositingFilter = isDark ? "plusL" : "plusD"
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        for tile in tiles { color(tile) }
        move()
    }

    /// Large enough for the grown icon, so that it stays sharp.
    private func drawIcon(_ tile: Tile) {
        if case .window = tile.entry, tile.picture != nil { return }
        tile.icon.contents = OpenApps.shared.picture(of: tile.entry, size: max(chosen.largest, 64))
        if tile.entry.app?.id == ClockIcon.id { drawHands(tile) }
    }

    private func drawHands(_ tile: Tile) {
        guard let isDark = ClockIcon.isDark, tile.entry.app.flatMap(OwnIcons.shared.version) == nil else {
            tile.hands?.layer.removeFromSuperlayer()
            tile.hands = nil
            return
        }
        let hands = tile.hands ?? ClockIcon.Hands()
        hands.isDark = isDark
        guard tile.hands == nil else { return }
        tile.hands = hands
        tile.icon.addSublayer(hands.layer)
        hands.show(.now)
        // The tile is not in the Dock yet.
        Task { [weak self] in self?.runClock() }
    }

    /// Once a second, and only while there is a clock to be seen.
    private func runClock() {
        ticking?.invalidate()
        ticking = nil
        let clocks = tiles.compactMap(\.hands)
        guard isShown, !isClosed, !clocks.isEmpty else { return }
        let now = Date.now
        for hands in clocks { hands.show(now) }
        // A little after the full second, so that it is never still the one before.
        let next = Timer(timeInterval: 1.01 - now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.runClock() }
        }
        next.tolerance = 0.03
        RunLoop.main.add(next, forMode: .common)
        ticking = next
    }
    private var ticking: Timer?
    var isTicking: Bool { ticking != nil }
    var clockHands: [CGAffineTransform] { tiles.compactMap(\.hands).flatMap(\.turned) }

    /// At midnight Calendar gets a new date.
    func newDay() { for tile in tiles where tile.entry.app?.id == CalendarIcon.id { drawIcon(tile) } }

    private func restingMiddles() -> [ObjectIdentifier: CGFloat] {
        Dictionary(uniqueKeysWithValues: zip(tiles, layout.resting(slots, presence: presence)).map { (ObjectIdentifier($0), $1.middle) })
    }

    /// Everything glides from its old place to its new one.
    private func slide(from before: [ObjectIdentifier: CGFloat]) {
        let now = restingMiddles()
        for tile in tiles { if let old = before[ObjectIdentifier(tile)], let new = now[ObjectIdentifier(tile)], tile.presence > 0.5 { tile.offset += old - new } }
    }

    // MARK: Movement

    private func move() {
        guard !isClosed else { return }
        isStill = false
        if let link {
            if link.isPaused { last = CACurrentMediaTime(); link.isPaused = false }
            return
        }
        last = CACurrentMediaTime()
        let link = displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// For good. The link would keep this view in memory, so no new one is made while the window closes.
    func stop() {
        isClosed = true
        link?.invalidate()
        link = nil
        holding?.cancel()
        springing?.cancel()
        runClock()
    }
    private var isClosed = false

    @objc private func step(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        // Making a new link for every movement of the pointer is slow, so it waits a moment and then only pauses.
        if isStill {
            calm += 1
            if calm > 6 { link.isPaused = true }
        } else {
            calm = 0
            advance(by: min(now - last, 0.05), at: now)
        }
        last = now
    }

    func advance(by time: Double, at now: CFTimeInterval) {
        let isCalm = isCalm ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        var isMoving = false
        func approach(_ value: inout CGFloat, _ goal: CGFloat, _ speed: Double, _ enough: CGFloat = 0.002) {
            value += (goal - value) * (isCalm ? 1 : 1 - exp(-time * speed))
            if abs(goal - value) < enough { value = goal } else { isMoving = true }
        }
        var isDragging = guest != nil
        var gone: Tile?
        if case .move(let tile, let isOut) = grip { isDragging = true; if isOut { gone = tile } }
        // Sliding in and out takes Apple's Dock 0.41 seconds, with the same soft start and end both times.
        let place: CGFloat = isShown ? 1 : 0
        if slide != place {
            let step = isCalm ? 1 : time / 0.41
            slide = place > slide ? min(slide + step, 1) : max(slide - step, 0)
            isMoving = true
        }
        // Apple's icons take a tenth of a second to grow, softly at both ends.
        let goal: CGFloat = (pointer ?? trail != nil || menuTile != nil) && grows && !isDragging ? 1 : 0
        if growth != goal {
            let step = isCalm ? 1 : time / 0.11
            growth = goal > growth ? min(growth + step, 1) : max(growth - step, 0)
            isMoving = true
        }
        for tile in tiles {
            approach(&tile.presence, tile.isLeaving || tile === gone ? 0 : 1, 16)
            approach(&tile.offset, 0, 16, 0.2)
        }
        let left = tiles.filter { $0.isLeaving && $0.presence == 0 }
        if !left.isEmpty {
            for tile in left { for layer in tile.layers { layer.removeFromSuperlayer() } }
            tiles.removeAll { tile in left.contains { $0 === tile } }
        }
        if draw(now, isCalm) { isMoving = true }
        if !isMoving {
            isStill = true
            if !isShown {
                trail = nil
                growth = 0
                link?.invalidate()
                link = nil
                onHidden()
            }
        }
    }

    /// True while an icon still jumps.
    private func draw(_ now: CFTimeInterval, _ isCalm: Bool) -> Bool {
        places = layout.places(slots, presence: presence, pointer: lastPointer, strength: strength)
        guard let first = places.first, let end = places.last else { return false }
        let bottom = margin - (1 - out) * way
        var isJumping = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if icons.frame != bounds { icons.frame = bounds }
        // Whole points, because the glass would otherwise be drawn a little beside its own edge.
        // Its dark rim lies outside of it, so it is a point shorter at both ends.
        let (start, stop) = ((first.start - layout.side).rounded() + 1, (end.end + layout.side).rounded() - 1)
        let bar = rect(middle: (start + stop) / 2, away: bottom, length: stop - start, height: layout.thickness)
        glass.place(bar, radius: layout.radius, isUpright: side != .bottom)
        for (tile, place) in zip(tiles, places) {
            let middle = place.middle + tile.offset
            if tile.entry.isSeparator {
                tile.icon.frame = rect(middle: middle.rounded(.down) + 0.5, away: bottom + (layout.thickness - layout.line) / 2, length: 1, height: layout.line)
                tile.icon.opacity = Float(tile.presence)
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
            var frame = rect(middle: middle, away: bottom + layout.padding + lift, length: place.size, height: place.size)
            if case .move(let moved, _) = grip, moved === tile, let point = window?.mouseLocationOutsideOfEventStream ?? pointer {
                // It hangs on the pointer, in its normal size.
                frame = NSRect(x: point.x - layout.tile / 2, y: point.y - layout.tile / 2, width: layout.tile, height: layout.tile)
            }
            tile.icon.frame = frame
            let isDark = tile === dropTile || tile === menuTile || { if case .press(let pressed, _) = grip { pressed === tile } else { false } }()
            tile.icon.opacity = tile === guest ? 0.4 : isDark ? 0.6 : 1
            tile.icon.zPosition = { if case .move(let moved, _) = grip { moved === tile } else { false } }() ? 5 : 0
            tile.hands?.place(in: frame.size)
            tile.corner.frame = NSRect(x: frame.width * 0.62, y: 0, width: frame.width * 0.38, height: frame.width * 0.38)
            let dot = layout.dot
            tile.dot.frame = rect(middle: middle, away: bottom + 4, length: dot, height: dot)
            tile.dot.cornerRadius = dot / 2
            if !tile.badge.isHidden { placeBadge(tile, on: frame) }
            tile.bar.isHidden = tile.progress == nil
            if let progress = tile.progress { placeBar(tile, on: frame, progress) }
        }
        CATransaction.commit()
        placeLabel(bottom)
        showCursor()
        return isJumping
    }

    private func placeBar(_ tile: Tile, on icon: NSRect, _ progress: Double) {
        let height = max((icon.width * 0.11).rounded(), 5), width = (icon.width * 0.8).rounded()
        tile.bar.frame = NSRect(x: (icon.midX - width / 2).rounded(), y: (icon.minY + icon.width * 0.1).rounded(), width: width, height: height)
        tile.bar.cornerRadius = height / 2
        tile.done.frame = NSRect(x: 2, y: 2, width: max((width - 4) * progress, height - 4), height: height - 4)
        tile.done.cornerRadius = (height - 4) / 2
    }

    func showProgress() {
        for tile in tiles { if case .folder(let path) = tile.entry { tile.progress = FolderProgress.shared.value(of: path) } }
        if isShown { move() }
    }

    private func placeBadge(_ tile: Tile, on icon: NSRect) {
        // Measured on Apple's Dock.
        let height = (icon.width * 0.38).rounded(), size = height * 0.53
        let count = CGFloat((tile.number.string as? String ?? "").count)
        let width = max(height, count * size * 0.62 + height * 0.6)
        tile.badge.frame = NSRect(x: (icon.maxX - width - icon.width * 0.01).rounded(), y: (icon.maxY - height * 0.975).rounded(), width: width, height: height)
        tile.badge.cornerRadius = height / 2
        tile.number.fontSize = size
        tile.number.frame = NSRect(x: 0, y: (height - size * 1.2) / 2, width: width, height: size * 1.2)
    }

    /// The room an icon takes once it is out and has grown, so that nothing above it is ever in its way.
    private func fullSize(_ icon: NSRect) -> NSRect {
        let depth = grows ? layout.largest : layout.tile, edge = margin + layout.padding
        return switch side {
        case .bottom: NSRect(x: icon.minX, y: edge, width: icon.width, height: depth)
        case .left: NSRect(x: edge, y: icon.minY, width: depth, height: icon.height)
        case .right: NSRect(x: bounds.width - edge - depth, y: icon.minY, width: depth, height: icon.height)
        }
    }

    private func placeLabel(_ bottom: CGFloat) {
        let under = grip == nil && dropTile == nil && guest == nil && menuTile == nil && out > 0.6 ? pointer.flatMap(tile(at:)) : nil
        if under?.entry != hovered {
            hovered = under?.entry
            if !hasKeys { onHover(hovered, under.map { fullSize($0.icon.frame) } ?? .zero) }
        }
        if label.alphaValue != seen { label.alphaValue = seen }
        if case .move(let tile, true) = grip {
            label.show(text("Remove"), at: NSPoint(x: tile.icon.frame.midX, y: tile.icon.frame.maxY + 4), side: .bottom, in: bounds)
            return
        }
        guard grip == nil || dropTile != nil, menuTile == nil, !isHeld, seen > 0, let tile = dropTile ?? (pointer ?? trail).flatMap(tile(at:)), !tile.entry.isSeparator else {
            if !label.isHidden { label.isHidden = true }
            named = nil
            return
        }
        let icon = tile.icon.frame
        let point = switch side {
        case .bottom: NSPoint(x: icon.midX, y: icon.maxY + 3)
        case .left: NSPoint(x: icon.maxX + 3, y: icon.midY)
        case .right: NSPoint(x: icon.minX - 3, y: icon.midY)
        }
        // Looking up a name reads the disk, so it is asked only when the pointer comes to another icon.
        if named?.entry != tile.entry { named = (tile.entry, OpenApps.shared.name(of: tile.entry)) }
        label.show(named?.name ?? "", at: point, side: side, in: bounds)
    }

    /// The dividing line changes the size, and the pointer says so. macOS lets only the app in front change it, unless told otherwise.
    private func showCursor() {
        let resizes = if case .resize = grip { true } else { grip == nil && menuTile == nil && pointer.flatMap(tile(at:))?.entry.isSeparator == true }
        guard resizes || isResizeCursor else { return }
        if !isResizeCursor { Self.allowCursor }
        isResizeCursor = resizes
        (resizes ? side == .bottom ? NSCursor.resizeUpDown : .resizeLeftRight : .arrow).set()
    }

    private static let allowCursor: Void = {
        typealias Connection = @convention(c) () -> Int32
        typealias Set = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2)
        guard let connection = dlsym(everywhere, "_CGSDefaultConnection"), let set = dlsym(everywhere, "CGSSetConnectionProperty") else { return }
        let me = unsafeBitCast(connection, to: Connection.self)()
        _ = unsafeBitCast(set, to: Set.self)(me, me, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }()

    /// Files held over something open it after the time that is set for this on the Mac.
    private func spring() {
        springing?.cancel()
        springing = nil
        let store = UserDefaults.standard
        guard let entry = dropTile?.entry, store.object(forKey: "com.apple.springing.enabled") as? Bool ?? true else { return }
        let delay = store.object(forKey: "com.apple.springing.delay") as? Double ?? 0.5
        springing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(delay, 0.2)))
            guard let self, !Task.isCancelled, dropTile?.entry == entry else { return }
            onSpring(entry)
        }
    }

    // MARK: VoiceOver

    /// One icon, as VoiceOver and other helpers see it.
    private nonisolated final class Item: NSAccessibilityElement {
        // Only used on the main thread, on which macOS asks.
        nonisolated(unsafe) var press: @MainActor () -> Void = {}, menu: @MainActor () -> Void = {}
        override func accessibilityPerformPress() -> Bool { let press = press; MainActor.assumeIsolated { press() }; return true }
        override func accessibilityPerformShowMenu() -> Bool { let menu = menu; MainActor.assumeIsolated { menu() }; return true }
    }

    override func accessibilityChildren() -> [Any]? {
        tiles.filter { !$0.isLeaving && !$0.entry.isSeparator }.map { tile in
            let item = Item()
            item.press = { [weak self] in self?.onClick(tile.entry, [], tile.icon.frame) }
            // Afterwards, because a menu keeps the one who asked waiting.
            item.menu = { [weak self] in DispatchQueue.main.async { self?.showMenu(tile) } }
            item.setAccessibilityParent(self)
            item.setAccessibilityRole(.button)
            item.setAccessibilityLabel(OpenApps.shared.name(of: tile.entry))
            item.setAccessibilityFrameInParentSpace(tile.icon.frame)
            let badge = tile.badge.isHidden ? "" : tile.number.string as? String ?? ""
            item.setAccessibilityValue([tile.dot.isHidden ? "" : text("Open"), badge].filter { !$0.isEmpty }.joined(separator: ", "))
            return item
        }
    }

    // MARK: Pointer

    /// Also between the Dock and the edge of the screen, and on icons that have grown out of it.
    func contains(_ point: NSPoint) -> Bool {
        let bar = glass.bar, here = along(point)
        guard let first = places.first, let end = places.last, away(point) >= 0 else { return false }
        // While it still slides in, it already counts as being there. A quick hand would otherwise send it away again.
        let top = isShown ? margin + layout.thickness : side == .bottom ? bar.maxY : side == .left ? bar.maxX : bounds.width - bar.minX
        if away(point) <= top { return here >= first.start - layout.side && here <= end.end + layout.side }
        guard let index = places.firstIndex(where: { here >= $0.start && here < $0.end }) else { return false }
        return away(point) <= top - layout.thickness + layout.padding + places[index].size
    }

    private func tile(at point: NSPoint) -> Tile? {
        let here = along(point)
        return places.firstIndex { here >= $0.start && here < $0.end }.flatMap { tiles.indices.contains($0) ? tiles[$0] : nil }
    }

    // MARK: Keyboard

    private(set) var hasKeys = false
    /// The name above the icons, as long as one is shown.
    var shownName: String? { label.isHidden ? nil : named?.name }
    private var search = KeySearch(), selected: Tile?
    var onKeysEnd: () -> Void = {}

    override var acceptsFirstResponder: Bool { hasKeys }

    func takeKeys() {
        hasKeys = true
        search = KeySearch()
        select(tiles.first { !$0.isLeaving && !$0.entry.isSeparator })
    }

    func giveKeys() {
        guard hasKeys else { return }
        hasKeys = false
        selected = nil
        pointer = nil
        onKeysEnd()
    }

    /// The selection is shown as if the pointer were there: the icon grows and has its name above it.
    private func select(_ tile: Tile?) {
        guard let tile, let index = tiles.firstIndex(where: { $0 === tile }) else { return }
        selected = tile
        // Icons move aside while they grow, so the place is looked for at which this one is in the middle.
        let settled = tiles.map { $0.isLeaving ? CGFloat(0) : 1 }, resting = layout.resting(slots, presence: settled)
        guard let first = resting.first, let last = resting.last else { return }
        let middle = stride(from: first.start, through: last.end, by: 2).min { one, other in
            func away(_ point: CGFloat) -> CGFloat { abs((grows ? layout.places(slots, presence: settled, pointer: point, strength: 1) : resting)[index].middle - point) }
            return away(one) < away(other)
        } ?? resting[index].middle
        let place = rect(middle: middle, away: margin + layout.thickness / 2, length: 0, height: 0)
        pointer = place.origin
    }

    override func keyDown(with event: NSEvent) {
        let all = tiles.filter { !$0.isLeaving && !$0.entry.isSeparator }
        guard hasKeys, !all.isEmpty else { return super.keyDown(with: event) }
        // An app can end while its icon is selected.
        let index = all.firstIndex { $0 === selected } ?? 0, tile = all[index]
        let isUpright = side != .bottom
        func step(_ way: Int) { select(all[(index + way + all.count) % all.count]) }
        switch Int(event.keyCode) {
        case kVK_Escape: giveKeys()
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space:
            let icon = tile.icon.frame
            giveKeys()
            onClick(tile.entry, event.modifierFlags.intersection([.command, .option]), icon)
        case kVK_LeftArrow where !isUpright, kVK_UpArrow where isUpright: step(-1)
        case kVK_RightArrow where !isUpright, kVK_DownArrow where isUpright: step(1)
        case kVK_Tab: step(event.modifierFlags.contains(.shift) ? -1 : 1)
        case kVK_Home: select(all.first)
        case kVK_End: select(all.last)
        case kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow:
            showMenu(tile)
            giveKeys()
        default:
            guard event.modifierFlags.isDisjoint(with: [.command, .control]), let letters = event.characters, letters.first?.isLetter == true || letters.first?.isNumber == true else { return }
            if let found = search.type(letters, at: event.timestamp, in: all.map { OpenApps.shared.name(of: $0.entry) }) { select(all[found]) }
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        giveKeys()
        let point = convert(event.locationInWindow, from: nil)
        guard let tile = tile(at: point) else { return }
        if event.modifierFlags.contains(.control) { return showMenu(tile) }
        if case .separator = tile.entry { grip = .resize(from: point, tile: layout.tile); return }
        grip = .press(tile, point)
        holding = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, !Task.isCancelled, case .press(let pressed, _) = grip else { return }
            grip = nil
            showMenu(pressed)
        }
        move()
    }

    /// A deep press on a trackpad shows all windows of an open app.
    override func pressureChange(with event: NSEvent) {
        guard event.stage == 2, case .press(let tile, _) = grip, case .app(let app) = tile.entry, let running = OpenApps.shared.running(app) else { return }
        holding?.cancel()
        grip = nil
        move()
        onForceClick(running)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        switch grip {
        case .press(let tile, let start):
            guard hypot(point.x - start.x, point.y - start.y) > 6 else { return }
            holding?.cancel()
            guard tile.entry.isMovable else { return }
            grip = .move(tile, isOut: false)
            pointer = nil
            carry(tile, to: point)
        case .move(let tile, _): carry(tile, to: point)
        case .resize(let start, let tile):
            let most = most, size = min(tile + away(point) - away(start), most)
            // With Option only the sizes in which icons are drawn sharpest, as in Apple's Dock.
            let new = event.modifierFlags.contains(.option) ? [16, 32, 64, 128].filter { $0 <= max(most, 16) }.min { abs($0 - size) < abs($1 - size) }! : size.rounded()
            if new != Choices.tile { Choices.tile = new }
        case nil: break
        }
    }

    /// The others make room while the icon is carried along the Dock.
    private func carry(_ tile: Tile, to point: NSPoint) {
        let isOut = away(point) > margin + layout.thickness * 1.9
        grip = .move(tile, isOut: isOut)
        if !isOut { put(tile, at: along(point)) }
        move()
    }

    private func put(_ tile: Tile, at place: CGFloat) {
        let before = restingMiddles()
        let others = tiles.filter { $0 !== tile }
        let places = layout.resting(others.map { $0.entry.isSeparator ? .separator : .icon }, presence: others.map(\.presence))
        let index = DockEntry.allowed(places.count { $0.middle < place }, for: tile.entry, in: others.map(\.entry))
        var new = others
        new.insert(tile, at: index)
        guard !zip(new, tiles).allSatisfy({ $0 === $1 }) || new.count != tiles.count else { return }
        tiles = new
        slide(from: before)
    }

    override func mouseUp(with event: NSEvent) {
        holding?.cancel()
        let point = convert(event.locationInWindow, from: nil), was = grip
        grip = nil
        move()
        switch was {
        case .press(let tile, _):
            if contains(point), self.tile(at: point) === tile { onClick(tile.entry, event.modifierFlags, tile.icon.frame) }
        case .move(let tile, let isOut):
            waiting = nil
            tile.offset = 0
            if isOut { tile.isLeaving = !OpenApps.shared.isOpen(tile.entry) }
            onChange(tile.entry, tiles.filter { !$0.isLeaving }.map(\.entry), isOut)
        case .resize, nil: break
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        giveKeys()
        if let tile = tile(at: convert(event.locationInWindow, from: nil)) { showMenu(tile) }
    }

    private func showMenu(_ tile: Tile) {
        holding?.cancel()
        FolderPanel.shared.close()
        Previews.shared.dismiss(tile.entry)
        menuTile = tile
        label.isHidden = true
        move()
        let menu = TileMenu.make(tile.entry), icon = tile.icon.frame, size = menu.size
        // Menus hang down from their upper left corner.
        let corner = switch side {
        case .bottom: NSPoint(x: icon.midX - size.width / 2, y: margin + layout.padding + max(icon.height, layout.tile) + 10 + size.height)
        case .left: NSPoint(x: icon.maxX + 12, y: icon.midY + size.height / 2)
        case .right: NSPoint(x: icon.minX - 12 - size.width, y: icon.midY + size.height / 2)
        }
        menu.popUp(positioning: nil, at: corner, in: self)
        menuTile = nil
        pointer = nil
        move()
    }

    // MARK: Things dragged here from elsewhere

    private func files(_ info: any NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    /// An app, a folder or a file held between two icons wants a place in the Dock.
    private func entry(for files: [URL]) -> DockEntry? {
        guard files.count == 1, let file = files.first else { return nil }
        let path = file.standardizedFileURL.path(percentEncoded: false), short = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        if file.pathExtension == "app" { return Bundle(url: file)?.bundleIdentifier.map { .app(DockApp(id: $0, path: short)) } }
        return .folder(short)
    }

    /// Apps stand before the dividing line, folders and files behind it.
    private func belongs(_ entry: DockEntry, at place: CGFloat) -> Bool {
        guard let line = tiles.firstIndex(where: { $0.entry == .separator(1) }), places.indices.contains(line) else { return true }
        return (place < places[line].middle) == (entry.app != nil)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let point = convert(sender.draggingLocation, from: nil), here = along(point), files = files(sender)
        defer { move() }
        guard !files.isEmpty else { return [] }
        let entry = entry(for: files).flatMap { belongs($0, at: here) ? $0 : nil }
        if let index = places.firstIndex(where: { here >= $0.start && here < $0.end }), tiles.indices.contains(index), tiles[index] !== guest {
            let tile = tiles[index], place = places[index]
            // On the icon itself, not between two of them.
            // The Trash and folders take most of what comes near, so that they don't step aside for a file meant for them.
            let isOnIcon = entry == nil || abs(here - place.middle) < place.length * (tile.entry.app == nil ? 0.42 : 0.28)
            if isOnIcon, let operation = operation(tile.entry, files, sender) {
                dropTile = tile
                if let guest { guest.isLeaving = true; self.guest = nil }
                return operation
            }
        }
        dropTile = nil
        guard let entry, !tiles.contains(where: { $0.entry == entry && $0 !== guest && !$0.isLeaving }) else {
            if let guest { guest.isLeaving = true; self.guest = nil }
            return []
        }
        if guest == nil {
            let tile = make(entry, presence: 0)
            tiles.append(tile)
            guest = tile
        }
        if let guest { put(guest, at: here) }
        return sender.draggingSourceOperationMask.contains(.link) ? .link : .generic
    }

    private func operation(_ entry: DockEntry, _ files: [URL], _ info: any NSDraggingInfo) -> NSDragOperation? {
        let mask = info.draggingSourceOperationMask
        switch entry {
        case .app(let app): return app.process != nil || files.contains { $0.pathExtension == "app" } ? nil : mask.contains(.generic) ? .generic : .copy
        case .folder(let path):
            guard OpenApps.isFolder(path) else { return nil }
            // Holding Option leaves only copying, holding Command only moving.
            let isMove = mask.contains(.generic) || mask.contains(.move)
            return isMove && (!mask.contains(.copy) || FileMover.moves(files, to: URL(filePath: path))) ? .move : .copy
        case .drive(let path):
            // Copied, as in Finder, unless it comes from the same drive.
            guard FileManager.default.isWritableFile(atPath: path) else { return nil }
            return !mask.contains(.copy) || (mask.contains(.generic) || mask.contains(.move)) && FileMover.moves(files, to: URL(filePath: path)) ? .move : .copy
        // "Delete" asks the source to do it, so that is only the last choice. Otherwise both would.
        case .trash: return [.generic, .move, .delete].first { mask.contains($0) }
        case .window, .separator: return nil
        }
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { endDrag() }
    override func draggingEnded(_ sender: any NSDraggingInfo) { endDrag() }

    private func endDrag() {
        dropTile = nil
        if let guest { guest.isLeaving = true }
        guest = nil
        if let waiting { self.waiting = nil; show(waiting) }
        move()
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let files = files(sender)
        if let tile = dropTile, let operation = operation(tile.entry, files, sender) {
            dropTile = nil
            // Afterwards, so that a question does not keep the app from which the files came waiting.
            let entry = tile.entry
            DispatchQueue.main.async { self.onDrop(files, entry, operation) }
            return true
        }
        guard let tile = guest else { return false }
        guest = nil
        waiting = nil
        onChange(tile.entry, tiles.filter { !$0.isLeaving }.map(\.entry), false)
        return true
    }
}

/// The name above an icon: a bubble of glass with a small tip, as in Apple's Dock.
final class DockLabel: NSView {
    private let name = PlainText(labelWithString: "")

    /// Vibrancy and smoothing would make the letters bolder than in Apple's Dock.
    private final class PlainText: NSTextField {
        override var allowsVibrancy: Bool { false }
        override func draw(_ dirtyRect: NSRect) {
            NSGraphicsContext.current?.cgContext.setShouldSmoothFonts(false)
            super.draw(dirtyRect)
        }
    }

    private static let tip: CGFloat = 7
    /// Glass has only round corners, so the tip is cut out of a second one.
    private let bubble = DockGlass(isLabel: true), tipHolder = NSView(), tipGlass = DockGlass(isLabel: true), tipMask = CAShapeLayer()
    private var size = NSSize.zero
    /// For which bubble and which place of the tip the shape was drawn.
    private var drawn: (NSSize, NSPoint)?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        bubble.cornerRadius = 12
        tipGlass.cornerRadius = 0
        tipGlass.isFlat = true
        tipHolder.wantsLayer = true
        tipHolder.layer?.mask = tipMask
        tipHolder.addSubview(tipGlass)
        name.font = .systemFont(ofSize: 14)
        name.textColor = NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 1, alpha: 0.88) : NSColor(white: 0, alpha: 0.85) }
        name.lineBreakMode = .byTruncatingTail
        name.cell?.usesSingleLineMode = true
        name.alignment = .center
        for view in [bubble, tipHolder, name] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// The tip touches `point`.
    func show(_ title: String, at point: NSPoint, side: DockSide, in area: NSRect) {
        let tip = Self.tip
        if name.stringValue != title || size == .zero {
            name.stringValue = title
            size = name.intrinsicContentSize
        }
        // Long names end with dots before they leave the screen or the window of the Dock.
        let room = switch side { case .bottom: min(area.width - 8, 600); case .left: area.width - point.x - tip - 4; case .right: point.x - tip - 4 }
        let body = NSSize(width: max(min(ceil(size.width) + 22, room), 40), height: 25)
        var frame = switch side {
        case .bottom: NSRect(x: point.x - body.width / 2, y: point.y, width: body.width, height: body.height + tip)
        case .left: NSRect(x: point.x, y: point.y - body.height / 2, width: body.width + tip, height: body.height)
        case .right: NSRect(x: point.x - body.width - tip, y: point.y - body.height / 2, width: body.width + tip, height: body.height)
        }
        if side == .bottom { frame.origin.x = min(max(frame.minX, 4), area.width - frame.width - 4) }
        // Whole points keep the letters sharp and the shape the same.
        frame.origin = NSPoint(x: frame.minX.rounded(), y: frame.minY.rounded())
        if isHidden { isHidden = false }
        defer { bubble.tune(); tipGlass.tune() }
        let inner = NSRect(x: side == .left ? tip : 0, y: side == .bottom ? tip : 0, width: body.width, height: body.height)
        // At the edge of the screen the bubble stops and the tip goes on, but never past the round corner.
        let end = switch side {
        case .bottom: NSPoint(x: min(max((point.x - frame.minX).rounded(), 21), frame.width - 21), y: 0)
        default: NSPoint(x: (point.x - frame.minX).rounded(), y: (body.height / 2).rounded(.down))
        }
        if self.frame.size != frame.size { self.frame = frame }
        shift(to: frame)
        guard drawn == nil || drawn! != (frame.size, end) else { return }
        drawn = (frame.size, end)
        name.frame = NSRect(x: inner.minX, y: inner.minY + ((inner.height - size.height) / 2).rounded(.down), width: inner.width, height: size.height).insetBy(dx: ceil(size.width) + 22 > room ? 10 : 0, dy: 0)
        bubble.frame = inner
        tipHolder.frame = bounds
        // Larger than the tip, because the edges of glass are lighter or darker.
        tipGlass.frame = bounds.insetBy(dx: -20, dy: -20)
        // The tip flows out of the bubble and is round at its end.
        func spot(_ along: CGFloat, _ away: CGFloat) -> NSPoint {
            switch side {
            case .bottom: NSPoint(x: end.x + along, y: away)
            case .left: NSPoint(x: away, y: end.y + along)
            case .right: NSPoint(x: frame.width - away, y: end.y + along)
            }
        }
        let path = CGMutablePath()
        path.move(to: spot(-12, tip))
        path.addCurve(to: spot(-2.5, 1), control1: spot(-7, tip), control2: spot(-5, 2.5))
        path.addCurve(to: spot(2.5, 1), control1: spot(-1, 0), control2: spot(1, 0))
        path.addCurve(to: spot(12, tip), control1: spot(5, 2.5), control2: spot(7, tip))
        path.closeSubpath()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tipMask.path = path
        CATransaction.commit()
    }
}
