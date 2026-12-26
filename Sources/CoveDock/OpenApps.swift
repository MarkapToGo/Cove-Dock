import AppKit
import DockCore

/// Which apps are open, in the order in which they were opened, and what a click does to them.
final class OpenApps: NSObject {
    static let shared = OpenApps()

    private(set) var open: [DockApp] = []
    /// Their processes. Asking macOS for the kind of every running program is slow, so it is done only when one comes or goes.
    private(set) var processes: [(id: String, app: NSRunningApplication, pid: pid_t)] = []
    /// Apps that are starting. Their icons jump until they are ready.
    private(set) var starting: Set<String> = []
    private var watch: NSKeyValueObservation?
    private var icons: [String: NSImage] = [:]

    func start() {
        // This also notices apps that change into one without a Dock icon, which the notifications do not.
        watch = NSWorkspace.shared.observe(\.runningApplications, options: [.initial]) { _, _ in
            Task { @MainActor in OpenApps.shared.update() }
        }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(update), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(ended(_:)), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        update()
    }

    @objc private func ended(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        Windows.shared.forget(app.processIdentifier)
    }

    @objc private func update() {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
        let now: [DockApp] = apps.compactMap { app in
            guard let id = app.bundleIdentifier, let path = app.bundleURL?.path(percentEncoded: false) else { return nil }
            return DockApp(id: id, path: path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path)
        }
        processes = apps.compactMap { app in app.bundleIdentifier.map { ($0, app, app.processIdentifier) } }
        let ready = Set(apps.filter(\.isFinishedLaunching).compactMap(\.bundleIdentifier))
        let still = starting.subtracting(ready)
        guard now != open || still != starting else { return }
        // The newest come first among the recent ones.
        for app in now where !open.contains(app) && !DockEntry.left.contains(app.id) { Choices.recent = [app] + Choices.recent.filter { $0.id != app.id } }
        open = now
        starting = still
        Windows.shared.update()
        NotificationCenter.default.post(name: .dockChanged, object: nil)
    }

    var entries: [DockEntry] {
        let isThere: (DockApp) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
        return DockEntry.arrange(
            kept: Choices.kept.filter(isThere), open: open, recent: Choices.isOn(Choices.recentKey) ? Choices.recent.filter(isThere) : [], showsRecent: Choices.isOn(Choices.recentKey),
            folders: Choices.folders, windows: Choices.isOn(Choices.intoAppKey) ? [] : Windows.shared.shrunk
        )
    }

    func isOpen(_ entry: DockEntry) -> Bool { if case .app(let app) = entry { open.contains { $0.id == app.id } } else { false } }

    func running(_ app: DockApp) -> NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: app.id).first }

    /// Opening an app that is open brings it to the front, and gives it a new window if it has none. Apple's Dock does the same.
    func click(_ entry: DockEntry) {
        switch entry {
        case .app(let app):
            if !open.contains(where: { $0.id == app.id }) {
                starting.insert(app.id)
                NotificationCenter.default.post(name: .dockChanged, object: nil)
            }
            NSWorkspace.shared.openApplication(at: URL(filePath: app.path), configuration: .init()) { _, _ in
                Task { @MainActor in OpenApps.shared.started(app) }
            }
        case .folder(let path): show(URL(filePath: path, directoryHint: .isDirectory))
        case .window(let window): Windows.shared.open(window)
        case .trash: show(URL.homeDirectory.appending(path: ".Trash", directoryHint: .isDirectory))
        case .separator: break
        }
    }

    /// Also after a failure, so that nothing jumps forever.
    private func started(_ app: DockApp) {
        guard starting.remove(app.id) != nil else { return }
        NotificationCenter.default.post(name: .dockChanged, object: nil)
    }

    func open(_ files: [URL], with app: DockApp) {
        NSWorkspace.shared.open(files, withApplicationAt: URL(filePath: app.path), configuration: .init()) { _, _ in }
    }

    /// Folders open in Cove if it is there.
    func show(_ folder: URL) {
        if let cove = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "app.cove.Cove") {
            NSWorkspace.shared.open([folder], withApplicationAt: cove, configuration: .init()) { _, _ in }
        } else {
            NSWorkspace.shared.open(folder)
        }
    }

    func name(of entry: DockEntry) -> String {
        switch entry {
        case .app(let app): running(app)?.localizedName ?? displayName(app.path)
        case .folder(let path): displayName(path)
        case .window(let window): window.title.isEmpty ? displayName(window.app.path) : window.title
        case .trash: text("Trash")
        case .separator: ""
        }
    }

    private func displayName(_ path: String) -> String {
        let name = FileManager.default.displayName(atPath: path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    /// Kept, because reading an icon takes far longer than drawing it.
    func icon(of entry: DockEntry) -> NSImage? {
        switch entry {
        case .app(let app): return app.id == CalendarIcon.id ? calendar(app) : icon(app.path)
        case .folder(let path): return icon(path)
        case .window(let window): return icon(window.app.path)
        case .trash:
            let isFull = UserDefaults(suiteName: "com.apple.dock")?.bool(forKey: "trash-full") == true
            // Its look follows the look of the icons, not that of the windows, as in Apple's Dock.
            let theme = UserDefaults.standard.string(forKey: "AppleIconAppearanceTheme") ?? ""
            let isDark = theme.hasSuffix("Dark") || theme.hasSuffix("Automatic") && NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            guard let icon = NSImage(named: isFull ? NSImage.trashFullName : NSImage.trashEmptyName) else { return nil }
            let size = NSSize(width: 256, height: 256), picture = NSImage(size: size)
            NSAppearance(named: isDark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
                picture.lockFocus()
                icon.draw(in: NSRect(origin: .zero, size: size))
                picture.unlockFocus()
            }
            return picture
        case .separator: return nil
        }
    }

    /// Drawn once a day.
    private func calendar(_ app: DockApp) -> NSImage {
        let day = Calendar.current.startOfDay(for: .now), key = "calendar \(day.timeIntervalSince1970)"
        if let icon = icons[key] { return icon }
        let icon = CalendarIcon.draw(on: icon(app.path))
        icons[key] = icon
        return icon
    }

    private func icon(_ path: String) -> NSImage {
        if let icon = icons[path] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icons[path] = icon
        return icon
    }
}
