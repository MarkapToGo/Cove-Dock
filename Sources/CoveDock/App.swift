import AppKit
import DockCore

/// A Dock of its own beside Apple's. This first version changes nothing in the system: Apple's Dock stays as it is.
@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var docks: [DockController] = []
    private var monitors: [Any] = []
    private let menu = StatusMenu()

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Choices.prepare()
        menu.show()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(build), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        center.addObserver(self, selector: #selector(build), name: .choicesChanged, object: nil)
        center.addObserver(self, selector: #selector(refresh), name: .dockChanged, object: nil)
        OpenApps.shared.start()
        build()
        // The pointer has to be noticed everywhere, or a hidden Dock would never come out.
        let kinds: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: kinds, handler: { [weak self] _ in MainActor.assumeIsolated { self?.pointerMoved() } }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: kinds, handler: { [weak self] event in MainActor.assumeIsolated { self?.pointerMoved() }; return event }) { monitors.append(monitor) }
    }

    private func pointerMoved() {
        let point = NSEvent.mouseLocation
        for dock in docks { dock.pointerMoved(to: point) }
    }

    @objc private func build() {
        let screens = Choices.everyScreen ? NSScreen.screens : Array(NSScreen.screens.prefix(1))
        for dock in docks { dock.close() }
        docks = screens.map(DockController.init)
        // Shown for a moment, so that it is clear where it is.
        for dock in docks { dock.peek() }
    }

    @objc private func refresh() { for dock in docks { dock.refresh() } }
}

extension Notification.Name {
    static let dockChanged = Notification.Name("DockChanged"), choicesChanged = Notification.Name("ChoicesChanged")
}

func text(_ key: String) -> String { Bundle.main.localizedString(forKey: key, value: key, table: nil) }
