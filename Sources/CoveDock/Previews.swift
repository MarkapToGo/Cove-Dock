import AppKit
import Combine
import DockCore
import SwiftUI

/// Live pictures of an app's windows above its icon. Apple's Dock has nothing like it, so it can be turned off.
final class Previews {
    static let shared = Previews()

    private var panel: NSPanel?, dock: DockController?, shown: DockEntry?, hovered: DockEntry?, clicked: DockEntry?
    private var opening: Task<Void, Never>?, watching: Task<Void, Never>?, peeking: Task<Void, Never>?
    private var peek: NSPanel?, ghost: NSPanel?
    /// A menu is open or a window is being dragged, so the preview stays although the pointer has left it.
    private var isBusy = false
    private var model: PreviewModel?

    /// Where a preview starts: above the icon, which moves with the pointer.
    func hover(_ entry: DockEntry?, icon: NSRect, dock: DockController) {
        opening?.cancel()
        hovered = entry
        if entry != clicked { clicked = nil }
        guard Choices.isOn(Choices.previewsKey), let entry, entry != clicked, case .app(let app) = entry else { return }
        opening = Task {
            // From one app to the next it is quick.
            try? await Task.sleep(for: .milliseconds(panel == nil ? 350 : 60))
            guard !Task.isCancelled, shown != entry else { return }
            guard let running = OpenApps.shared.running(app) else { return close() }
            let height = Choices.previewHeight, found = await Windows.shared.all(of: running, largest: height * 4, on: ownScreen(icon))
            guard !Task.isCancelled, hovered == entry else { return }
            if found.isEmpty, Windows.shared.isBlind { return tell(entry, icon, dock) }
            if found.isEmpty { close() } else { open(entry, app, running, found, icon, dock) }
        }
    }

    /// After a click it stays away until the pointer has been somewhere else.
    func dismiss(_ entry: DockEntry?) {
        clicked = entry
        opening?.cancel()
        close()
    }

    private func open(_ entry: DockEntry, _ app: DockApp, _ running: NSRunningApplication, _ found: [(Windows.Item, CGImage?)], _ icon: NSRect, _ dock: DockController) {
        watching?.cancel()
        endPeek()
        self.dock?.view.isHeld = false
        let area = (NSScreen.screens.first { $0.frame.intersects(icon) } ?? NSScreen.screens[0]).visibleFrame.insetBy(dx: 8, dy: 8)
        let model = PreviewModel(app: app, height: Choices.previewHeight, room: dock.view.side == .bottom ? area.width - 60 : area.width * 0.45, tall: dock.view.side == .bottom ? area.maxY - icon.maxY - 10 : area.height)
        model.set(found)
        model.act = { [weak self] window, deed in self?.act(window, deed, entry, app) }
        model.actOnApp = { [weak self] deed in self?.act(on: running, deed, entry, app) }
        model.onDrag = { [weak self] window, isOver in self?.drag(window, app, isOver) }
        model.onPoint = { [weak self] window in self?.point(at: window) }
        let host = PreviewHost(rootView: PreviewContent(model: model))
        host.onMove = { [weak model] in model?.move(to: $0) }
        host.onMiddleClick = { [weak model] in if let model, let window = model.windows.first(where: { $0.id == model.pointed }) { model.act(window, .close) } }
        host.onRightClick = { [weak self, weak model, weak host] event in
            guard let self, let model, let host, let window = model.windows.first(where: { $0.id == model.pointed }) else { return }
            isBusy = true
            endPeek()
            NSMenu.popUpContextMenu(menu(window, model), with: event, for: host)
            isBusy = false
        }
        host.onScroll = { [weak model] x, y, isNew in
            guard let model, !model.isList else { return false }
            // Windows on other desktops can only be brought to the front.
            if isNew { model.swipe = Swipe() }
            if let way = model.swipe.move(x: x, y: y, side: dock.view.side), let window = model.windows.first(where: { $0.id == model.pointed }), window.element != nil {
                if way == .away { model.act(window, .place(.all)) } else if !window.isShrunk { model.act(window, .shrink) }
            }
            return true
        }
        let isNew = panel == nil, panel = panel ?? make()
        panel.contentView = host
        (self.panel, self.dock, self.model, shown) = (panel, dock, model, entry)
        dock.view.isHeld = true
        place(panel, host.fittingSize, icon, dock.view.side, area, moves: !isNew)
        if isNew {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            fadeIn(panel)
        }
        // Stays while the pointer is on the icon, on the way up, or on the pictures. Until then the pictures stay up to date.
        watching = Task {
            var misses = 0, rounds = 0, known = found.map { Shape(id: $0.0.id, size: $0.0.frame?.size) }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(150))
                // The window went away while its picture was carried, so nobody told that it was let go.
                if ghost != nil, NSEvent.pressedMouseButtons == 0 {
                    ghost?.close()
                    (ghost, isBusy) = (nil, false)
                }
                misses = isBusy || hovered == entry || panel.frame.insetBy(dx: -16, dy: -16).contains(NSEvent.mouseLocation) ? 0 : misses + 1
                if misses > 1 { break }
                // After a window was closed, another one can be under a pointer that didn't move.
                if !isBusy { host.look(at: NSEvent.mouseLocation) }
                rounds += 1
                guard rounds % 6 == 0 else { continue }
                let now = await Windows.shared.all(of: running, largest: model.isList ? 0 : model.height * 4, on: ownScreen(icon))
                if Task.isCancelled { return }
                if now.isEmpty { break }
                model.set(now)
                // Windows that came, went or have another size change the size of the preview.
                let shapes = now.map { Shape(id: $0.0.id, size: $0.0.frame?.size) }
                if shapes != known {
                    known = shapes
                    host.layoutSubtreeIfNeeded()
                    place(panel, host.fittingSize, icon, dock.view.side, area, moves: true)
                }
            }
            if !Task.isCancelled { close() }
        }
    }

    /// Without a permission there is nothing to show. That is said here, or it would look like a fault.
    private func tell(_ entry: DockEntry, _ icon: NSRect, _ dock: DockController) {
        watching?.cancel()
        endPeek()
        self.dock?.view.isHeld = false
        let area = (NSScreen.screens.first { $0.frame.intersects(icon) } ?? NSScreen.screens[0]).visibleFrame.insetBy(dx: 8, dy: 8)
        let host = NSHostingView(rootView: PreviewNote(
            allow: { [weak self] in self?.dismiss(entry); SettingsWindow.shared.show() },
            turnOff: { [weak self] in self?.dismiss(entry); UserDefaults.standard.set(false, forKey: Choices.previewsKey) }
        ))
        let isNew = panel == nil, panel = panel ?? make()
        panel.contentView = host
        (self.panel, self.dock, model, shown) = (panel, dock, nil, entry)
        dock.view.isHeld = true
        place(panel, host.fittingSize, icon, dock.view.side, area, moves: !isNew)
        if isNew {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            fadeIn(panel)
        }
        watching = Task {
            var misses = 0
            while !Task.isCancelled, misses < 2 {
                try? await Task.sleep(for: .milliseconds(150))
                misses = hovered == entry || panel.frame.insetBy(dx: -16, dy: -16).contains(NSEvent.mouseLocation) ? 0 : misses + 1
            }
            if !Task.isCancelled { close() }
        }
    }

    private struct Shape: Equatable { var id: Int, size: CGSize? }

    private func fadeIn(_ panel: NSPanel) { NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 1 } }

    private func make() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.acceptsMouseMovedEvents = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        return panel
    }

    private func place(_ panel: NSPanel, _ size: NSSize, _ icon: NSRect, _ side: DockSide, _ area: NSRect, moves: Bool) {
        var place = switch side {
        case .bottom: NSPoint(x: icon.midX - size.width / 2, y: icon.maxY + 10)
        case .left: NSPoint(x: icon.maxX + 10, y: icon.midY - size.height / 2)
        case .right: NSPoint(x: icon.minX - 10 - size.width, y: icon.midY - size.height / 2)
        }
        place.x = max(min(place.x, area.maxX - size.width), area.minX).rounded()
        place.y = max(min(place.y, area.maxY - size.height), area.minY).rounded()
        let frame = NSRect(origin: place, size: size)
        guard moves, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return panel.setFrame(frame, display: true) }
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().setFrame(frame, display: true) }
    }

    private func act(_ window: Windows.Item, _ deed: PreviewModel.Deed, _ entry: DockEntry, _ app: DockApp) {
        endPeek()
        switch deed {
        case .show: dismiss(entry); Windows.shared.show(window, of: app)
        case .fill: dismiss(entry); Windows.shared.fillScreen(window, of: app)
        // The others stay visible, so that several windows can be closed one after the other.
        case .close: Windows.shared.close(window)
        case .shrink: Windows.shared.shrink(window)
        case .closeOthers: for other in model?.windows ?? [] where other.id != window.id { Windows.shared.close(other) }
        case .place(let place):
            let area = freeArea(NSScreen.screens.first { $0.frame.intersects(cocoa(window.frame ?? .zero)) } ?? NSScreen.screens[0])
            dismiss(entry)
            Windows.shared.move(window, to: place.frame(in: area).origin, size: place.frame(in: area).size, of: app)
        }
    }

    private func act(on running: NSRunningApplication, _ deed: PreviewModel.AppDeed, _ entry: DockEntry, _ app: DockApp) {
        endPeek()
        switch deed {
        case .closeAll: for window in model?.windows ?? [] { Windows.shared.close(window) }
        case .hide: dismiss(entry); if running.isHidden { running.unhide(); running.activate(options: []) } else { running.hide() }
        case .quit: dismiss(entry); running.terminate()
        case .forceQuit: dismiss(entry); DockActions.forceQuit(running, OpenApps.shared.name(of: .app(app)), asks: !NSEvent.modifierFlags.contains(.option))
        }
    }

    private func menu(_ window: Windows.Item, _ model: PreviewModel) -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ deed: PreviewModel.Deed) { menu.addItem(actionItem(text(title)) { model.act(window, deed) }) }
        add("Bring to Front", .show)
        guard window.element != nil else { return menu }
        menu.addItem(.separator())
        add("Fill Screen", .place(.all))
        add("Left Half", .place(.left))
        add("Right Half", .place(.right))
        add("Full Screen", .fill)
        menu.addItem(.separator())
        add(window.isShrunk ? "Bring Back" : "Minimize", .shrink)
        add("Close", .close)
        if model.windows.count > 1 { add("Close Others", .closeOthers) }
        return menu
    }

    /// The screen of this Dock, if it shall show only the windows there. A Dock that is the only one has to show all.
    private func ownScreen(_ icon: NSRect) -> CGRect? {
        guard Choices.isOn(Choices.ownScreenKey), Choices.isOn(Choices.everyScreenKey), NSScreen.screens.count > 1 else { return nil }
        return NSScreen.screens.first { $0.frame.intersects(icon) }.map { cocoa($0.frame) }
    }

    /// macOS counts places of windows from the top of the first screen, AppKit from its bottom.
    private func cocoa(_ frame: CGRect) -> NSRect { NSRect(x: frame.minX, y: NSScreen.screens[0].frame.maxY - frame.maxY, width: frame.width, height: frame.height) }

    /// What the menu bar and a Dock that is always visible leave over, from the upper left corner.
    private func freeArea(_ screen: NSScreen) -> CGRect {
        let all = NSScreen.screens.map(\.frame), docks = Edges.standing(all, at: Choices.side, onAll: Choices.isOn(Choices.everyScreenKey)).map { all[$0] }
        let hasDock = !Choices.isOn(Choices.hidesKey) && docks.contains(screen.frame)
        return cocoa(hasDock ? Self.free(screen.visibleFrame, on: screen.frame, side: Choices.side, depth: Choices.layout.thickness + 10) : screen.visibleFrame)
    }

    /// `visible` may already leave room for Apple's Dock at the same edge, which is not taken off twice.
    static func free(_ visible: NSRect, on screen: NSRect, side: DockSide, depth: CGFloat) -> NSRect {
        var area = visible
        switch side {
        case .bottom: area.origin.y = max(visible.minY, screen.minY + depth); area.size.height = visible.maxY - area.minY
        case .left: area.origin.x = max(visible.minX, screen.minX + depth); area.size.width = visible.maxX - area.minX
        case .right: area.size.width = min(visible.maxX, screen.maxX - depth) - visible.minX
        }
        return area
    }

    // MARK: Dragging a window out

    private func drag(_ window: Windows.Item, _ app: DockApp, _ isOver: Bool) {
        guard window.element != nil, let panel, let model else { return }
        let mouse = NSEvent.mouseLocation, size = model.size(of: window)
        if !isOver {
            if ghost == nil {
                isBusy = true
                endPeek()
                let ghost = make(), view = NSView()
                view.wantsLayer = true
                view.layer?.contents = model.pictures[window.id] ?? OpenApps.shared.icon(of: .app(app))
                view.layer?.contentsGravity = .resizeAspect
                ghost.contentView = view
                ghost.ignoresMouseEvents = true
                ghost.alphaValue = 0.85
                ghost.level = NSWindow.Level(rawValue: panel.level.rawValue + 1)
                self.ghost = ghost
            }
            ghost?.setFrame(NSRect(x: mouse.x - size.width / 2, y: mouse.y - size.height / 2, width: size.width, height: size.height), display: true)
            ghost?.orderFrontRegardless()
            return
        }
        ghost?.close()
        ghost = nil
        isBusy = false
        // Let go over the preview: nothing happens.
        guard !panel.frame.contains(mouse), let frame = window.frame else { return }
        let area = freeArea(NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.screens[0]), top = NSScreen.screens[0].frame.maxY - mouse.y
        dismiss(shown)
        // The middle of the title bar comes to the pointer, and the title bar stays within reach.
        Windows.shared.move(window, to: CGPoint(x: mouse.x - frame.width / 2, y: min(max(top - 14, area.minY), area.maxY - 40)), of: app)
    }

    // MARK: The window in full size

    private func point(at window: Windows.Item?) {
        let isOpen = peek != nil
        peeking?.cancel()
        guard let window, let frame = window.frame, !window.isShrunk, Choices.isOn(Choices.peekKey) else { return endPeek() }
        peeking = Task {
            try? await Task.sleep(for: .milliseconds(isOpen ? 80 : 500))
            guard !Task.isCancelled, let picture = await Windows.shared.picture(of: window, largest: max(frame.width, frame.height) * 2), !Task.isCancelled, panel != nil else { return }
            endPeek()
            let top = NSScreen.screens[0].frame.maxY
            let peek = NSPanel(contentRect: NSRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            peek.isOpaque = false
            peek.backgroundColor = .clear
            peek.hidesOnDeactivate = false
            peek.isReleasedWhenClosed = false
            peek.ignoresMouseEvents = true
            peek.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
            peek.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            let view = NSView()
            view.wantsLayer = true
            view.layer?.contents = picture
            view.layer?.contentsGravity = .resize
            peek.contentView = view
            peek.alphaValue = 0
            peek.orderFrontRegardless()
            self.peek = peek
            fadeIn(peek)
        }
    }

    private func endPeek() {
        peeking?.cancel()
        peek?.close()
        peek = nil
    }

    private func close() {
        watching?.cancel()
        endPeek()
        ghost?.close()
        (ghost, isBusy) = (nil, false)
        guard let panel else { return }
        dock?.view.isHeld = false
        (self.panel, dock, model, shown) = (nil, nil, nil, nil)
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.1; panel.animator().alphaValue = 0 }, completionHandler: { MainActor.assumeIsolated { panel.close() } })
    }
}

/// Takes the first click, although its window is never in front. The middle button closes a window, as in a browser.
/// SwiftUI notices the pointer only in the app in front, which a Dock never is, so it is followed here.
final class PreviewHost<Content: View>: NSHostingView<Content> {
    var onMiddleClick = {}, onMove: (CGPoint?) -> Void = { _ in }, onRightClick: (NSEvent) -> Void = { _ in }
    /// How far the fingers went to the right and up, and whether a new swipe begins. Tells whether it was used.
    var onScroll: (CGFloat, CGFloat, Bool) -> Bool = { _, _, _ in false }
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        self.area = area
    }

    private func tell(_ event: NSEvent) { tell(convert(event.locationInWindow, from: nil)) }
    private func tell(_ point: NSPoint) { onMove(CGPoint(x: point.x, y: isFlipped ? point.y : bounds.height - point.y)) }

    /// Where the pointer is now, on the screen, without waiting until it moves.
    func look(at place: NSPoint) {
        guard let window else { return }
        let point = convert(window.convertPoint(fromScreen: place), from: nil)
        if bounds.contains(point) { tell(point) } else { onMove(nil) }
    }

    override func mouseMoved(with event: NSEvent) { super.mouseMoved(with: event); tell(event) }
    override func mouseEntered(with event: NSEvent) { super.mouseEntered(with: event); tell(event) }
    override func mouseExited(with event: NSEvent) { super.mouseExited(with: event); onMove(nil) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func rightMouseDown(with event: NSEvent) { onRightClick(event) }

    override func scrollWheel(with event: NSEvent) {
        // The rest of the movement after the fingers have left does not count.
        let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1, isSwipe = event.hasPreciseScrollingDeltas && event.momentumPhase.isEmpty
        if !isSwipe || !onScroll(event.scrollingDeltaX * sign, -event.scrollingDeltaY * sign, event.phase.contains(.began)) { super.scrollWheel(with: event) }
    }

    override func otherMouseUp(with event: NSEvent) { if event.buttonNumber == 2 { onMiddleClick() } else { super.otherMouseUp(with: event) } }
}

final class PreviewModel: ObservableObject {
    enum Deed { case show, close, shrink, fill, closeOthers, place(WindowPlace) }
    enum AppDeed { case closeAll, hide, quit, forceQuit }

    /// `room` is how wide it may become, `tall` how high.
    let app: DockApp, height: CGFloat, room: CGFloat, tall: CGFloat
    @Published private(set) var windows: [Windows.Item] = []
    @Published private(set) var pictures: [Int: CGImage] = [:]
    @Published private(set) var pointed: Int?
    @Published private(set) var isOver = false
    var swipe = Swipe()
    var actOnApp: (AppDeed) -> Void = { _ in }
    /// A window is dragged, and at the end once more with true.
    var onDrag: (Windows.Item, Bool) -> Void = { _, _ in }
    var act: (Windows.Item, Deed) -> Void = { _, _ in }
    var onPoint: (Windows.Item?) -> Void = { _ in }

    init(app: DockApp, height: CGFloat, room: CGFloat, tall: CGFloat = 1000) { (self.app, self.height, self.room, self.tall) = (app, height, room, tall) }

    func set(_ found: [(Windows.Item, CGImage?)]) {
        windows = found.map(\.0)
        // A shrunk window gives no new picture, so it keeps its last one.
        let known = pictures
        pictures = Dictionary(uniqueKeysWithValues: Set(windows.map(\.id)).compactMap { id in (found.first { $0.0.id == id }?.1 ?? known[id]).map { (id, $0) } })
    }

    /// Where each window is, from the upper left corner of the preview.
    var places: [Int: CGRect] = [:]

    /// The visible part of the list, which can be longer.
    var listArea: CGRect?

    func move(to point: CGPoint?) {
        if isOver != (point != nil) { isOver = point != nil }
        let window = point.flatMap { point in !isList || listArea?.contains(point) != false ? windows.first { places[$0.id]?.contains(point) == true } : nil }
        guard window?.id != pointed else { return }
        pointed = window?.id
        onPoint(window)
    }

    func size(of window: Windows.Item) -> CGSize {
        Rows.size(of: window.frame?.size ?? pictures[window.id].map { CGSize(width: $0.width, height: $0.height) }, height: height)
    }

    var rows: [[Windows.Item]] { Rows.fill(windows.map { size(of: $0).width + 12 }, gap: 6, room: room).map { $0.map { windows[$0] } } }

    /// Only titles: when the user wants it so, or when the pictures would fill more than three rows.
    var isList: Bool { height == 0 || rows.count > 3 || CGFloat(rows.count) * (height + 37) + 40 > tall }
    var listHeight: CGFloat { max(27, min(CGFloat(windows.count) * 27, 14 * 27, tall - 46)) }
}

struct PreviewContent: View {
    @ObservedObject var model: PreviewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(nsImage: OpenApps.shared.icon(of: .app(model.app)) ?? NSImage()).resizable().frame(width: 18, height: 18)
                Text(OpenApps.shared.name(of: .app(model.app))).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                if model.windows.count > 1 { Text("\(model.windows.count)").font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit() }
                Spacer(minLength: 14)
                appButtons.opacity(model.isOver ? 1 : 0)
            }
            .padding(.horizontal, 6)
            if model.isList {
                ScrollView {
                    VStack(spacing: 1) { ForEach(model.windows) { PreviewRow(model: model, window: $0) } }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(width: 320, height: model.listHeight)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.listArea = $0 }
            } else {
                VStack(spacing: 6) {
                    ForEach(Array(model.rows.enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 6) { ForEach(row) { window in PreviewItem(model: model, window: window, size: model.size(of: window)) } }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(10)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .fixedSize()
    }

    /// For the whole app. They appear with the pointer, so that the preview stays calm.
    private var appButtons: some View {
        HStack(spacing: 2) {
            if model.windows.count > 1, model.windows.contains(where: { $0.element != nil }) { button("xmark.square", text("Close All Windows"), .closeAll) }
            button("eye.slash", text("Hide or Show"), .hide)
            button("power", text("Quit"), .quit)
            button("bolt.fill", text("Force Quit. Hold ⌥ to skip the question."), .forceQuit, Color(red: 0.76, green: 0.48, blue: 1))
        }
    }

    private func button(_ sign: String, _ title: String, _ deed: PreviewModel.AppDeed, _ color: Color = .primary) -> some View {
        Button { model.actOnApp(deed) } label: {
            Image(systemName: sign).font(.system(size: 11, weight: .semibold)).foregroundStyle(color).frame(width: 22, height: 20).background(.primary.opacity(0.1), in: .rect(cornerRadius: 6)).contentShape(.rect)
        }
        .buttonStyle(.plain).help(title).accessibilityLabel(title)
    }
}

/// The buttons of a window, in the colors macOS gives them, and a purple one that ends the whole app.
private struct WindowButtons: View {
    let model: PreviewModel, window: Windows.Item

    var body: some View {
        HStack(spacing: 6) {
            button("xmark", Color(red: 1, green: 0.37, blue: 0.34), text("Close")) { model.act(window, .close) }
            button("minus", Color(red: 1, green: 0.74, blue: 0.18), window.isShrunk ? text("Bring Back") : text("Minimize")) { model.act(window, .shrink) }
            button("arrow.up.left.and.arrow.down.right", Color(red: 0.16, green: 0.78, blue: 0.25), text("Full Screen")) { model.act(window, .fill) }
            button("bolt.fill", Color(red: 0.69, green: 0.36, blue: 0.96), text("Force Quit. Hold ⌥ to skip the question.")) { model.actOnApp(.forceQuit) }
        }
    }

    private func button(_ sign: String, _ color: Color, _ title: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: sign).font(.system(size: 7, weight: .bold)).foregroundStyle(.black.opacity(0.6)).frame(width: 14, height: 14).background(color, in: .circle).contentShape(.circle)
        }
        .buttonStyle(.plain).help(title).accessibilityLabel(title)
    }
}

private extension View {
    /// What a picture and a row of the list have in common.
    func acts(_ model: PreviewModel, _ window: Windows.Item) -> some View {
        contentShape(.rect)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.places[window.id] = $0 }
            .onTapGesture { model.act(window, .show) }
            .gesture(DragGesture(minimumDistance: 8).onChanged { _ in model.onDrag(window, false) }.onEnded { _ in model.onDrag(window, true) })
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.act(window, .show) }
    }
}

private struct PreviewTitle: View {
    let window: Windows.Item, isStrong: Bool

    var body: some View {
        HStack(spacing: 4) {
            if window.isShrunk { Image(systemName: "minus.circle").help(text("In the Dock")) }
            if window.isElsewhere { Image(systemName: "rectangle.on.rectangle").help(text("On another desktop")) }
            Text(window.title).lineLimit(1).truncationMode(.middle)
        }
        .foregroundStyle(Color.primary.opacity(window.isFront || isStrong ? 1 : 0.75))
    }
}

private struct PreviewRow: View {
    @ObservedObject var model: PreviewModel
    let window: Windows.Item

    var body: some View {
        let isOver = model.pointed == window.id
        HStack(spacing: 8) {
            PreviewTitle(window: window, isStrong: isOver).font(.system(size: 12))
            Spacer(minLength: 0)
            if isOver, window.element != nil { WindowButtons(model: model, window: window) }
        }
        .padding(.horizontal, 8).frame(height: 26)
        .background(Color.primary.opacity(isOver ? 0.18 : 0), in: .rect(cornerRadius: 7))
        .acts(model, window)
    }
}

private struct PreviewItem: View {
    @ObservedObject var model: PreviewModel
    let window: Windows.Item, size: CGSize

    var body: some View {
        let isOver = model.pointed == window.id
        VStack(spacing: 5) {
            Group {
                if let picture = model.pictures[window.id] {
                    Image(decorative: picture, scale: 2).resizable().interpolation(.high).scaledToFit().clipShape(.rect(cornerRadius: 6))
                } else {
                    Image(nsImage: OpenApps.shared.icon(of: .app(model.app)) ?? NSImage()).resizable().frame(width: 56, height: 56)
                }
            }
            .frame(width: size.width, height: size.height)
            .opacity(window.isShrunk ? 0.55 : 1)
            .overlay(alignment: .topLeading) { if isOver, window.element != nil { WindowButtons(model: model, window: window).padding(5).background(.black.opacity(0.35), in: .capsule).padding(6) } }
            PreviewTitle(window: window, isStrong: isOver).font(.system(size: 11)).frame(maxWidth: size.width)
        }
        .padding(6)
        .background(Color.primary.opacity(isOver ? 0.18 : 0), in: .rect(cornerRadius: 11))
        .acts(model, window)
    }
}

struct PreviewNote: View {
    var allow: () -> Void, turnOff: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text("Cove Dock can’t see your windows yet")).font(.system(size: 13, weight: .semibold))
            Text(text("It needs your permission to show previews here.")).font(.system(size: 12)).foregroundStyle(.secondary)
            HStack {
                Button(text("Allow …"), action: allow).buttonStyle(.borderedProminent)
                Button(text("Turn Off Previews"), action: turnOff)
            }.padding(.top, 8)
        }
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .fixedSize()
    }
}
