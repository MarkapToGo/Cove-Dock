import AppKit

/// Hides Apple's Dock and brings it back exactly as it was. macOS always keeps its Dock running, because it also
/// draws Mission Control. So it is told to hide and to wait for hours before it comes out.
///
/// A second small process watches this one. If this Dock quits, crashes or is forced to quit, Apple's comes back.
enum AppleDockKeeper {
    private static let domain = "com.apple.dock" as CFString, before = "AppleDockBefore"
    private static let keys = ["autohide", "autohide-delay"], away = 100_000.0
    private static var guardian: Process?

    /// Asked with every movement of the mouse, so it is kept.
    private(set) static var isHidden = UserDefaults.standard.dictionary(forKey: before) != nil
    static var wasHiding: Bool { (UserDefaults.standard.dictionary(forKey: before)?["autohide"] as? NSNumber)?.boolValue ?? false }

    /// The wish of the user stays when this Dock is closed, so Apple's is hidden again at the next start.
    static var isWanted: Bool {
        get { UserDefaults.standard.bool(forKey: "HidesApple") }
        set {
            UserDefaults.standard.set(newValue, forKey: "HidesApple")
            newValue ? hide() : restore()
            if isHidden { DockKey.take() }
        }
    }

    private static func hide() {
        UserDefaults.standard.synchronize()
        isHidden = UserDefaults.standard.dictionary(forKey: before) != nil
        if !isHidden {
            // Written down before anything changes, so that it can always be undone.
            var values: [String: Any] = [:]
            CFPreferencesAppSynchronize(domain)
            for key in keys { values[key] = CFPreferencesCopyAppValue(key as CFString, domain) }
            // This delay can only come from here. Written down as the wish of the user, it would keep Apple's Dock away for good.
            if (values["autohide-delay"] as? NSNumber)?.doubleValue == away { values["autohide-delay"] = nil }
            UserDefaults.standard.set(values, forKey: before)
            isHidden = true
            UserDefaults.standard.synchronize()
        }
        guard startGuardian() else { return restore() }
        // Already hidden, for example after a crash: then the Dock doesn't have to start again.
        guard (CFPreferencesCopyAppValue("autohide-delay" as CFString, domain) as? NSNumber)?.doubleValue != away else { return }
        set("autohide", kCFBooleanTrue)
        set("autohide-delay", away as CFNumber)
        restartDock()
    }

    static func restore() {
        DockKey.giveBack()
        guard let values = UserDefaults.standard.dictionary(forKey: before) else { return }
        for key in keys { set(key, key == "autohide-delay" && (values[key] as? NSNumber)?.doubleValue == away ? nil : values[key] as CFPropertyList?) }
        UserDefaults.standard.removeObject(forKey: before)
        isHidden = false
        UserDefaults.standard.synchronize()
        restartDock()
    }

    /// At the start. Values written down last time stay the true ones, even if the Mac was switched off in between.
    static func resume() { if isWanted { hide() } else { restore() } }

    private static func set(_ key: String, _ value: CFPropertyList?) {
        CFPreferencesSetAppValue(key as CFString, value, domain)
        CFPreferencesAppSynchronize(domain)
    }

    /// macOS starts it again by itself, with the new settings.
    static func restartDock() { for dock in NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock") { kill(dock.processIdentifier, SIGTERM) } }

    private static func startGuardian() -> Bool {
        if guardian?.isRunning == true { return true }
        let process = Process()
        process.executableURL = Bundle.main.executableURL
        process.arguments = ["--guard", "\(ProcessInfo.processInfo.processIdentifier)"]
        // Without it Apple's Dock could stay away, so a new one starts if it ends.
        process.terminationHandler = { @Sendable _ in Task { @MainActor in if isHidden, !startGuardian() { restore() } } }
        guard (try? process.run()) != nil else { return false }
        guardian = process
        return true
    }

    /// Runs in the second process. It ends when the Dock it watches is gone.
    static func watch(_ process: pid_t) -> Never {
        signal(SIGINT, SIG_IGN)
        signal(SIGHUP, SIG_IGN)
        // It sleeps until macOS wakes it, so it costs nothing.
        let isGone = DispatchSemaphore(value: 0)
        let source = DispatchSource.makeProcessSource(identifier: process, eventMask: .exit, queue: .global())
        // This runs on another thread. Swift would end the process if the closure belonged to the main one.
        source.setEventHandler { @Sendable in isGone.signal() }
        source.activate()
        // For a moment after its end macOS still knows the number, so the message counts more than the question.
        while kill(process, 0) == 0, isGone.wait(timeout: .now() + 60) == .timedOut {}
        // A new copy, for example after an update, takes over the hidden Dock.
        sleep(2)
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").filter { $0.processIdentifier != getpid() && $0.processIdentifier != process }
        if others.isEmpty { restore() }
        exit(0)
    }

    /// How windows shrink. Apple's Dock draws this, also while it is hidden.
    static var effect: String {
        get { CFPreferencesCopyAppValue("mineffect" as CFString, domain) as? String ?? "genie" }
        set { set("mineffect", newValue as CFString); restartDock() }
    }
}
