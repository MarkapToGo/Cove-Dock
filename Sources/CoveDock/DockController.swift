import AppKit
import DockCore

/// The Dock of one screen: a see-through window at the lower edge that lets every click through, except on the Dock itself.
final class DockController {
    private let screen: NSRect
    private let panel: NSPanel
    private let view: DockView
    private var leaving: Task<Void, Never>?

    init(screen: NSScreen) {
        self.screen = screen.frame
        let layout = Choices.layout
        let height = min(layout.largest + layout.thickness + 90, screen.frame.height)
        let frame = NSRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: height)
        panel = DockPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        view = DockView(frame: NSRect(origin: .zero, size: frame.size), layout: layout)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true
        // Just above Apple's Dock, which still slides out at the same edge.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        // A Dock that never hides would lie over full-screen apps.
        panel.collectionBehavior = Choices.hides ? [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary] : [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.contentView = view
        panel.setFrame(frame, display: false)
        view.onHidden = { [weak self] in self?.panel.orderOut(nil) }
        view.refresh()
        if !Choices.hides { show() }
    }

    func close() {
        leaving?.cancel()
        view.stop()
        panel.close()
    }

    func refresh() { view.refresh() }

    func peek() {
        show()
        if Choices.hides { leave(after: .seconds(3)) }
    }

    private func show() {
        leaving?.cancel()
        leaving = nil
        guard !view.isShown || !panel.isVisible else { return }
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
            view.pointer = nil
            view.isShown = false
        }
    }

    func pointerMoved(to point: NSPoint) {
        let here = NSPoint(x: point.x - screen.minX, y: point.y - screen.minY)
        // The lowest line belongs to Apple's Dock, so this one already comes out a little above it.
        let isAtEdge = NSMouseInRect(point, screen, false) && here.y < 5 && abs(here.x - screen.width / 2) < view.restingLength / 2
        let isInside = panel.isVisible && view.isShown && view.contains(here)
        if isInside || isAtEdge { show() } else if Choices.hides, view.isShown { leave(after: .milliseconds(250)) }
        if panel.ignoresMouseEvents == isInside { panel.ignoresMouseEvents = !isInside }
        view.pointer = isInside ? here : nil
    }
}

private final class DockPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    /// macOS would otherwise push the window up or to the side.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
