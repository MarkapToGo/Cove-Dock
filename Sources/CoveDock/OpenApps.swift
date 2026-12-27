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
    /// Icons as they are drawn, for all Docks together, and when the app was last changed.
    private var drawn: [String: (size: CGFloat, version: String, picture: AnyObject)] = [:]
    /// Icons that got another shape, because looking at one takes a few thousandths of a second.
    private var rounded: [String: (version: String, icon: NSImage)] = [:]
    private var settings: [NSKeyValueObservation] = [], trash: TrashWatch?

    func start() {
        // This also notices apps that change into one without a Dock icon, which the notifications do not.
        watch = NSWorkspace.shared.observe(\.runningApplications, options: [.initial]) { _, _ in
            Task { @MainActor in OpenApps.shared.update() }
        }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(update), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(ended(_:)), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        trash = TrashWatch()
        // Dark, clear or tinted icons.
        settings = [NSApp.observe(\.effectiveAppearance) { _, _ in Task { @MainActor in OpenApps.shared.forgetIcons() } }]
        update()
    }

    func forgetIcons() {
        drawn = [:]
        rounded = [:]
        NotificationCenter.default.post(name: .dockChanged, object: nil)
    }

    /// macOS can give the number of a program that has ended to another one, which must not get its icon.
    func forgetIcon(of process: pid_t) {
        dropPictures(of: process)
        GameIcons.shared.forget(process)
    }

    /// Its own, and the one on its windows that are in the Dock.
    private func dropPictures(of process: pid_t) {
        let key = DockApp(process: process, path: "").id
        for key in [key, "small " + key] { (drawn[key], rounded[key]) = (nil, nil) }
    }

    /// Its icon was found later.
    func drawAgain(_ process: pid_t) {
        dropPictures(of: process)
        NotificationCenter.default.post(name: .dockChanged, object: nil)
    }

    @objc private func ended(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        Windows.shared.forget(app.processIdentifier)
        forgetIcon(of: app.processIdentifier)
    }

    @objc private func update() {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
        let known = Self.identify(apps.map { ($0.bundleIdentifier, ($0.bundleURL ?? $0.executableURL)?.path(percentEncoded: false) ?? "", $0.processIdentifier) }), now = known.map(\.0)
        processes = zip(known, apps).map { ($0.0.id, $1, $0.1) }
        let ready = Set(apps.filter(\.isFinishedLaunching).compactMap(\.bundleIdentifier))
        let still = starting.subtracting(ready)
        guard now != open || still != starting else { return }
        // The newest come first among the recent ones.
        for app in now where !open.contains(app) && !DockEntry.left.contains(app.id) && app.process == nil { Choices.recent = [app] + Choices.recent.filter { $0.id != app.id } }
        open = now
        starting = still
        Windows.shared.update()
        NotificationCenter.default.post(name: .dockChanged, object: nil)
    }

    /// Which icon belongs to which process. Every one has its own, also programs without a package and further copies of an app.
    static func identify(_ all: [(id: String?, path: String, process: pid_t)]) -> [(DockApp, pid_t)] {
        var known = Set<String>()
        return all.map { id, path, process in
            let path = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
            // Finder and this Dock have no icon here, so another copy of them has none either.
            if let id, DockEntry.left.contains(id) || path.hasSuffix(".app") && known.insert(id).inserted { return (DockApp(id: id, path: path), process) }
            return (DockApp(process: process, path: path), process)
        }
    }

    var entries: [DockEntry] {
        let isThere: (DockApp) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
        // An app that was moved is found again. One that is gone stays, with a question mark, as in Apple's Dock.
        func found(_ app: DockApp) -> DockApp {
            guard !isThere(app), let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id), !url.path.contains("/.Trash/") else { return app }
            let path = url.path(percentEncoded: false)
            return DockApp(id: app.id, path: path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path)
        }
        return DockEntry.arrange(
            kept: Choices.kept.map(found), open: open, recent: Choices.isOn(Choices.recentKey) ? Choices.recent.filter { $0.path.hasSuffix(".app") && isThere($0) } : [], showsRecent: Choices.isOn(Choices.recentKey),
            folders: Choices.folders, drives: Drives.shared.paths, windows: Choices.isOn(Choices.intoAppKey) ? [] : Windows.shared.shrunk
        )
    }

    func isOpen(_ entry: DockEntry) -> Bool { if case .app(let app) = entry { open.contains { $0.id == app.id } } else { false } }

    func running(_ app: DockApp) -> NSRunningApplication? {
        if let known = processes.first(where: { $0.id == app.id }), !known.app.isTerminated { return known.app }
        if let process = app.process { return NSRunningApplication(processIdentifier: process) }
        return NSRunningApplication.runningApplications(withBundleIdentifier: app.id).first
    }

    /// Opening an app that is open brings it to the front, and gives it a new window if it has none. Apple's Dock does the same.
    func click(_ entry: DockEntry) {
        switch entry {
        case .app(let app):
            // Opening it would start another one.
            if app.process != nil {
                guard let running = running(app) else { return }
                running.unhide()
                running.activate(options: .activateAllWindows)
                return
            }
            guard FileManager.default.fileExists(atPath: app.path) else { return NSSound.beep() }
            if !open.contains(where: { $0.id == app.id }) {
                starting.insert(app.id)
                NotificationCenter.default.post(name: .dockChanged, object: nil)
            }
            NSWorkspace.shared.openApplication(at: URL(filePath: app.path), configuration: .init()) { _, _ in
                Task { @MainActor in OpenApps.shared.started(app) }
            }
        case .folder(let path):
            guard FileManager.default.fileExists(atPath: path) else { return NSSound.beep() }
            open(URL(filePath: path))
        case .drive(let path): show(URL(filePath: path, directoryHint: .isDirectory))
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

    /// Single files can stand beside the folders, as in Apple's Dock. A package such as a photo library counts as a file.
    static func isFolder(_ path: String) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue && !NSWorkspace.shared.isFilePackage(atPath: path)
    }

    /// A file opens in its app, a folder in Cove.
    func open(_ file: URL) { if Self.isFolder(file.path(percentEncoded: false)) { show(file) } else { NSWorkspace.shared.open(file) } }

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
        case .folder(let path), .drive(let path): displayName(path)
        case .window(let window): window.title.isEmpty ? displayName(window.app.path) : window.title
        case .trash: text("Trash")
        case .separator: ""
        }
    }

    /// As macOS shows it: in the language of the user, and without an ending that is hidden.
    func displayName(_ path: String) -> String {
        let name = FileManager.default.displayName(atPath: path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    /// The picture for a layer, twice as large as `size` for sharp screens. Kept, because reading an icon takes far longer than drawing it.
    func picture(of entry: DockEntry, size: CGFloat) -> AnyObject? {
        guard let (key, version) = version(of: entry) else { return nil }
        if let known = drawn[key], known.size == size, known.version == version { return known.picture }
        guard let icon = icon(of: entry)?.copy() as? NSImage else { return nil }
        icon.size = NSSize(width: size, height: size)
        // The format of macOS itself: drawn into a plain picture, white icons would turn slightly grey.
        let picture = icon.layerContents(forContentsScale: 2) as AnyObject
        drawn[key] = (size, version, picture)
        return picture
    }

    /// What the picture depends on. It is drawn again after an update of the app, at midnight, or when the Trash fills.
    private func version(of entry: DockEntry) -> (key: String, version: String)? {
        // The number tells apart two apps with the same date.
        func changed(_ path: String) -> String {
            guard let file = try? FileManager.default.attributesOfItem(atPath: path) else { return "missing" }
            return "\(file[.systemFileNumber] ?? "") \((file[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
        }
        switch entry {
        case .app(let app):
            let own = (OwnIcons.shared.version(of: app).map { " own \($0)" } ?? "") + (Choices.isOn(Choices.roundKey) ? " round" : "")
            return (app.process == nil ? app.path : app.id, (app.id == CalendarIcon.id ? "\(Calendar.current.startOfDay(for: .now))" : changed(app.path)) + own)
        // The date of a folder changes with every file in it, its icon does not.
        case .folder(let path):
            let look = Choices.look(of: path) == .stack ? "stack \(FolderStacks.shared.stack(of: path).version)" : ""
            return (path, FileManager.default.fileExists(atPath: path) ? look : "missing")
        // Another drive can have the same name later.
        case .drive(let path): return (path, Drives.shared.all.first { $0.path == path }?.id ?? "missing")
        case .window(let window): return version(of: .app(window.app)).map { ("small " + $0.key, $0.version) }
        case .trash: return ("trash", "\(TrashWatch.isFull)")
        case .separator: return nil
        }
    }

    private static var theme: String { UserDefaults.standard.string(forKey: "AppleIconAppearanceTheme") ?? "" }
    static var iconsAreDark: Bool { theme.hasSuffix("Dark") || theme.hasSuffix("Automatic") && NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    /// Neither clear nor tinted nor anything new.
    static var iconsAreColored: Bool { theme.isEmpty || theme.hasPrefix("Regular") }

    /// As it is, without another shape.
    private func plainIcon(of app: DockApp) -> NSImage? {
        if let own = OwnIcons.shared.icon(of: app) { return own }
        // A program without a package can have set an icon itself.
        if app.process != nil, !app.path.hasSuffix(".app"), let icon = running(app)?.icon {
            guard JavaIcon.isWanted(for: app.path, icon: icon) else { return icon }
            if let process = app.process, let own = GameIcons.shared.icon(of: process) { return own }
            return Self.iconsAreColored ? JavaIcon.draw(isDark: Self.iconsAreDark) : icon
        }
        if app.id == ClockIcon.id, let isDark = ClockIcon.isDark, let face = ClockIcon.face(on: icon(app.path), isDark: isDark) { return face }
        return app.id == CalendarIcon.id ? CalendarIcon.draw(on: icon(app.path)) : icon(app.path)
    }

    func icon(of entry: DockEntry) -> NSImage? {
        switch entry {
        case .app(let app):
            // The clear and tinted looks of macOS have no solid tile to compare with.
            guard Choices.isOn(Choices.roundKey), Self.iconsAreColored, let (key, version) = version(of: entry) else { return plainIcon(of: app) }
            if let known = rounded[key], known.version == version { return known.icon }
            guard let icon = plainIcon(of: app) else { return nil }
            let round = IconShape.fit(icon, isDark: Self.iconsAreDark)
            rounded[key] = (version, round)
            return round
        case .folder(let path): return (Choices.look(of: path) == .stack ? FolderStacks.shared.stack(of: path).picture : nil) ?? icon(path)
        case .drive(let path): return icon(path)
        case .window(let window): return self.icon(of: .app(window.app))
        case .trash:
            // Its look follows the look of the icons, not that of the windows, as in Apple's Dock.
            let isDark = Self.iconsAreDark
            guard let icon = NSImage(named: TrashWatch.isFull ? NSImage.trashFullName : NSImage.trashEmptyName) else { return nil }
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

    private func icon(_ path: String) -> NSImage {
        if !FileManager.default.fileExists(atPath: path), let unknown = NSImage(contentsOfFile: "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/GenericQuestionMarkIcon.icns") { return unknown }
        // Safari in Applications is only a link, whose own icon has a small arrow.
        return NSWorkspace.shared.icon(forFile: URL(filePath: path).resolvingSymlinksInPath().path(percentEncoded: false))
    }
}

/// Apple's Dock writes down whether the Trash is full, also while it is hidden. This tells at once when that changes.
final class TrashWatch: NSObject {
    private nonisolated(unsafe) static let store = UserDefaults(suiteName: "com.apple.dock")
    static var isFull: Bool { store?.bool(forKey: "trash-full") == true }

    override init() {
        super.init()
        Self.store?.addObserver(self, forKeyPath: "trash-full", context: nil)
        UserDefaults.standard.addObserver(self, forKeyPath: Self.theme, context: nil)
    }

    /// Whether icons are light, dark, clear or tinted.
    private nonisolated static let theme = "AppleIconAppearanceTheme"

    deinit {
        Self.store?.removeObserver(self, forKeyPath: "trash-full")
        UserDefaults.standard.removeObserver(self, forKeyPath: Self.theme)
    }

    nonisolated override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        let isTheme = keyPath == Self.theme
        Task { @MainActor in if isTheme { OpenApps.shared.forgetIcons() } else { NotificationCenter.default.post(name: .dockChanged, object: nil) } }
    }
}
