import AppKit
import DockCore

/// The Dock of one screen: a see-through window at the edge that lets every click through, except on the Dock itself.
final class DockController {
    private let screen: NSRect
    /// The menu bar. On the left and right Apple's Dock stands in the middle of what is below it.
    private let menuBar: CGFloat
    private let panel: DockPanel
    let view: DockView
    private var leaving: Task<Void, Never>?
    /// Whether the pointer was in or near this Dock the last time.
    private var wasNear = true
    /// Where the pointer was when the keyboard came to the Dock.
    private var keyPoint = NSPoint.zero

    init(screen: NSScreen) {
        self.screen = screen.frame
        menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        panel = DockPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        view = DockView(frame: .zero, layout: Choices.layout, side: Choices.side)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true
        // Just above Apple's Dock, which slides out at the same edge as long as it is not hidden.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        panel.contentView = view
        view.onKeysEnd = { [weak self] in self?.gaveKeys() }
        panel.onLoss = { [weak self] in self?.giveKeys() }
        view.onHidden = { [weak self] in self?.panel.orderOut(nil) }
        view.onForceClick = DockActions.showWindows
        view.onClick = { [weak self] entry, keys, icon in if let self { DockActions.click(entry, keys, icon: panel.convertToScreen(icon), dock: self) } }
        view.onHover = { [weak self] entry, icon in if let self { Previews.shared.hover(entry, icon: panel.convertToScreen(icon), dock: self) } }
        view.onChange = DockActions.changed
        view.onDrop = DockActions.dropped
        view.onSpring = DockActions.sprang
        apply()
    }

    func stands(on screen: NSScreen) -> Bool { self.screen == screen.frame && menuBar == screen.frame.maxY - screen.visibleFrame.maxY }

    /// Follows the settings, without a new window.
    func apply() {
        let layout = Choices.layout, side = Choices.side, hides = Choices.isOn(Choices.hidesKey)
        // Room for grown icons, jumping ones, and the names above them.
        let depth = layout.largest + layout.thickness + 90
        let frame = switch side {
        case .bottom: NSRect(x: screen.minX, y: screen.minY, width: screen.width, height: min(depth, screen.height))
        case .left: NSRect(x: screen.minX, y: screen.minY, width: depth + 260, height: screen.height - menuBar)
        case .right: NSRect(x: screen.maxX - depth - 260, y: screen.minY, width: depth + 260, height: screen.height - menuBar)
        }
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        view.grows = Choices.isOn(Choices.growsKey)
        view.apply(layout, side: side)
        // A Dock that never hides would lie over full-screen apps.
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, hides ? .fullScreenAuxiliary : .fullScreenNone]
        view.refresh()
        if !hides { show() } else if view.isShown { leave(after: .seconds(1)) }
    }

    func refresh() { view.refresh() }
    func showProgress() { view.showProgress() }

    // MARK: Keyboard

    var hasKeys: Bool { view.hasKeys }
    func isOnScreen(_ point: NSPoint) -> Bool { NSMouseInRect(point, screen, false) }

    /// The panel takes the keys without coming to the front as an app, so the window in use stays the one in use.
    func takeKeys() {
        Previews.shared.dismiss(nil)
        FolderPanel.shared.close()
        show()
        panel.takesKeys = true
        keyPoint = NSEvent.mouseLocation
        view.takeKeys()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(view)
    }

    func giveKeys() { view.giveKeys() }

    private func gaveKeys() {
        panel.takesKeys = false
        // Only a window that goes away gives the keys back to the one before.
        if panel.isKeyWindow { panel.orderOut(nil); panel.orderFrontRegardless() }
        if Choices.isOn(Choices.hidesKey) { leave(after: .milliseconds(100)) }
    }

    func close() {
        leaving?.cancel()
        view.stop()
        panel.close()
    }

    /// Shown for a moment, so that it is clear where it is.
    func peek(_ time: Duration = .seconds(3)) {
        show()
        if Choices.isOn(Choices.hidesKey) { leave(after: time) }
    }

    private func show() {
        leaving?.cancel()
        leaving = nil
        guard !view.isShown || !panel.isVisible else { return }
        Windows.shared.update()
        view.refresh()
        panel.orderFrontRegardless()
        view.isShown = true
    }

    private func leave(after time: Duration) {
        guard leaving == nil else { return }
        leaving = Task { [weak self] in
            try? await Task.sleep(for: time)
            guard let self, !Task.isCancelled else { return }
            leaving = nil
            if view.isBusy { return leave(after: .milliseconds(300)) }
            // The pointer rests on it. It goes once the pointer does.
            if view.pointer != nil { return }
            view.isShown = false
            view.pointer = nil
        }
    }

    func pointerMoved(to point: NSPoint, hides: Bool, grows: Bool) {
        if view.hasKeys {
            // The mouse takes over once it is really moved over the Dock.
            guard hypot(point.x - keyPoint.x, point.y - keyPoint.y) > 4, view.contains(NSPoint(x: point.x - panel.frame.minX, y: point.y - panel.frame.minY)) else { return }
            view.giveKeys()
        }
        // Nearly always the pointer is somewhere else, and there is nothing to do.
        let isNear = panel.frame.insetBy(dx: -2, dy: -2).contains(point)
        guard isNear || wasNear || view.isBusy || view.isShown && hides else { return }
        wasNear = isNear
        let here = NSPoint(x: point.x - panel.frame.minX, y: point.y - panel.frame.minY)
        // As long as Apple's Dock also comes out at this edge, this one already does a little before it.
        let edge: CGFloat = AppleDockKeeper.isHidden ? 3 : 5
        let (away, along) = switch view.side {
        case .bottom: (point.y - screen.minY, point.x - screen.midX)
        case .left: (point.x - screen.minX, point.y - panel.frame.midY)
        case .right: (screen.maxX - point.x, point.y - panel.frame.midY)
        }
        let isAtEdge = NSMouseInRect(point, screen.insetBy(dx: -1, dy: -1), false) && away < edge && abs(along) < view.restingLength / 2
        let isInside = panel.isVisible && view.isShown && NSMouseInRect(point, screen, false) && view.contains(here)
        if isInside || isAtEdge { show() } else if hides, view.isShown { if view.isBusy { leave(after: .zero) } else { view.isShown = false } }
        // While something is carried out of the Dock, the window has to go on noticing it.
        let takes = isInside || view.isBusy && !view.isHeld
        if panel.ignoresMouseEvents == takes { panel.ignoresMouseEvents = !takes }
        view.grows = grows
        view.pointer = isInside || isAtEdge ? here : nil
    }
}

final class DockPanel: NSPanel {
    /// Only while the user moves through the Dock with the keyboard.
    var takesKeys = false
    var onLoss: () -> Void = {}
    override var canBecomeKey: Bool { takesKeys }
    override func resignKey() { super.resignKey(); if takesKeys { onLoss() } }
    override var canBecomeMain: Bool { false }
    /// macOS would otherwise push the window up or to the side.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
