import AppKit
import DockCore

/// A Dock of its own beside Apple's. This first version changes nothing in the system: Apple's Dock stays as it is.
@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var docks: [DockController] = []
    private var monitors: [Any] = []
    private let menu = StatusMenu()

    static func main() {
        let arguments = CommandLine.arguments
        if arguments.count == 3, arguments[1] == "--guard", let process = pid_t(arguments[2]) { AppleDockKeeper.watch(process) }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        // Never seen, because this Dock has no menu bar, but ⌘W closes the settings with it.
        let bar = NSMenu(), window = NSMenuItem()
        window.submenu = NSMenu()
        window.submenu?.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        bar.addItem(window)
        app.mainMenu = bar
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let isFirst = Choices.prepare()
        menu.show()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(changedScreens), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        center.addObserver(self, selector: #selector(apply), name: .choicesChanged, object: nil)
        center.addObserver(self, selector: #selector(refresh), name: .dockChanged, object: nil)
        center.addObserver(self, selector: #selector(refresh), name: .picturesChanged, object: nil)
        center.addObserver(self, selector: #selector(showProgress), name: .progressChanged, object: nil)
        center.addObserver(self, selector: #selector(asked), name: .appAsks, object: nil)
        center.addObserver(self, selector: #selector(newDay), name: .NSCalendarDayChanged, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(started), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(changedSpace), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        endOthers()
        AppleDockKeeper.resume()
        DockKey.onPress = { [weak self] in self?.takeKeys() }
        LoginItems.shared.refresh()
        Drives.shared.start()
        OpenApps.shared.start()
        Signals.shared.start()
        // Apps that were opened before this Dock, for example at login, don't tell that they start.
        for app in Desktops.waiting(NSWorkspace.shared.runningApplications) { Desktops.started(app) }
        build()
        followSettings()
        Updater.shared.start()
        // Shown for a moment, so that it is clear where it is.
        for dock in docks { dock.peek() }
        if isFirst { DispatchQueue.main.async { self.welcome() } }
        // The pointer has to be noticed everywhere, or a hidden Dock would never come out.
        let kinds: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseUp, .flagsChanged]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: kinds, handler: { [weak self] _ in MainActor.assumeIsolated { self?.pointerMoved() } }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: kinds, handler: { [weak self] event in MainActor.assumeIsolated { self?.pointerMoved() }; return event }) { monitors.append(monitor) }
    }

    /// Called for every movement of the mouse, so what is the same for all Docks is asked only once.
    private func pointerMoved() {
        let point = NSEvent.mouseLocation, hides = Choices.isOn(Choices.hidesKey)
        // Control and Shift together turn growing around for as long as they are held, as in Apple's Dock.
        let grows = Choices.isOn(Choices.growsKey) != NSEvent.modifierFlags.isSuperset(of: [.control, .shift])
        for dock in docks { dock.pointerMoved(to: point, hides: hides, grows: grows) }
    }

    private func build() {
        // Both belong to a Dock that goes away now.
        Previews.shared.dismiss(nil)
        FolderPanel.shared.close()
        for dock in docks { dock.close() }
        docks = screens.map(DockController.init)
    }

    /// macOS also tells this when nothing about the screens is different, for example after sleep.
    @objc private func changedScreens() {
        if !isUpToDate { build() }
    }

    @objc private func changedSpace() {
        FolderPanel.shared.close()
        for dock in docks { dock.giveKeys() }
    }

    private var isUpToDate: Bool {
        let screens = screens
        return docks.count == screens.count && zip(docks, screens).allSatisfy { $0.stands(on: $1) }
    }

    /// A second copy, for example a newer version, takes over. Two Docks would fight over the same edge and over Apple's.
    private func endOthers() {
        let me = ProcessInfo.processInfo.processIdentifier
        func others() -> [NSRunningApplication] { NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").filter { $0.processIdentifier != me && $0.isFinishedLaunching && !$0.isTerminated } }
        guard !others().isEmpty else { return }
        for other in others() { other.terminate() }
        // It brings Apple's Dock back on its way out. Only after that may this one hide it.
        let end = Date.now + 3
        while Date.now < end, !others().isEmpty { RunLoop.current.run(until: .now + 0.05) }
    }

    /// A quit in the normal way brings Apple's Dock back at once. After anything else, the second process does.
    func applicationWillTerminate(_ notification: Notification) {
        AppleDockKeeper.restore()
        Updater.shared.finish()
    }

    /// Opening it a second time shows the settings, because there is no other window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        SettingsWindow.shared.show()
        return false
    }

    @objc private func apply() {
        if !isUpToDate { build() } else { for dock in docks { dock.apply() } }
        followSettings()
    }

    /// The only question at the very first start, because two Docks at the same edge get in each other's way.
    private func welcome() {
        let answer = DockActions.alert(text("Hide Apple’s Dock?"), text("Otherwise both Docks appear at the same edge of the screen. Apple’s Dock comes back when you quit Cove Dock, and you can change this in the settings at any time."), [text("Hide Apple’s Dock"), text("Not Now")])
        guard answer == .alertFirstButtonReturn else { return }
        AppleDockKeeper.isWanted = true
        Choices.changed()
    }

    private func followSettings() {
        menu.show()
        FolderProgress.shared.follow(Choices.folders.filter(OpenApps.isFolder))
        if AppleDockKeeper.isHidden { DockKey.take() } else { DockKey.giveBack() }
    }

    /// The keyboard goes to the Dock on the screen with the pointer, and back when the key is pressed again.
    private func takeKeys() {
        if let dock = docks.first(where: \.hasKeys) { return dock.giveKeys() }
        (docks.first { $0.isOnScreen(NSEvent.mouseLocation) } ?? docks.first)?.takeKeys()
    }

    @objc private func showProgress() { for dock in docks { dock.showProgress() } }

    @objc private func started(_ note: Notification) {
        if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { Desktops.started(app) }
    }

    private var screens: [NSScreen] {
        let all = NSScreen.screens
        return Edges.standing(all.map(\.frame), at: Choices.side, onAll: Choices.isOn(Choices.everyScreenKey)).map { all[$0] }
    }

    /// An app that asks for attention jumps, so a hidden Dock comes out for that.
    @objc private func asked() { for dock in docks { dock.peek(.milliseconds(2300)) } }

    /// macOS may tell this from another thread.
    @objc private nonisolated func newDay() { Task { @MainActor in for dock in self.docks { dock.view.newDay() } } }

    @objc private func refresh() {
        // Folders come and go with the other icons.
        FolderProgress.shared.follow(Choices.folders.filter(OpenApps.isFolder))
        for dock in docks { dock.refresh() }
    }
}

extension Notification.Name {
    static let dockChanged = Notification.Name("DockChanged"), choicesChanged = Notification.Name("ChoicesChanged")
}

func text(_ key: String) -> String { Bundle.main.localizedString(forKey: key, value: key, table: nil) }
func text(_ key: String, _ values: any CVarArg...) -> String { String(format: text(key), locale: .current, arguments: values) }
