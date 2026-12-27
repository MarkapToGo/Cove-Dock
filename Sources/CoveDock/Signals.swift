import AppKit

/// The numbers on the icons, and which apps ask for attention. macOS keeps both with its list of open apps, but has no
/// public way to read them. If a later macOS takes these functions away, there are no numbers, and everything else still works.
final class Signals {
    static let shared = Signals()

    private typealias Make = @convention(c) (CFAllocator?, pid_t) -> Unmanaged<CFTypeRef>?
    private typealias Read = @convention(c) (Int32, CFTypeRef, CFArray?) -> Unmanaged<CFDictionary>?

    private(set) var badges: [String: String] = [:]
    private(set) var asking: Set<String> = []
    private var timer: Timer?
    private static let wanted = ["StatusLabel", "LSWantsAttention"] as CFArray
    private let make: Make?, read: Read?

    private init() {
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2)
        make = dlsym(everywhere, "_LSASNCreateWithPid").map { unsafeBitCast($0, to: Make.self) }
        read = dlsym(everywhere, "_LSCopyApplicationInformation").map { unsafeBitCast($0, to: Read.self) }
    }

    func start() {
        guard make != nil, read != nil, timer == nil else { return }
        // Nobody sees the numbers while the screens are off.
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Signals.shared.timer?.fireDate = .distantFuture } }
        center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Signals.shared.timer?.fireDate = .now } }
        let timer = Timer(timeInterval: 1, repeats: true) { _ in MainActor.assumeIsolated { Signals.shared.update() } }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        update()
    }

    func update() {
        guard let make, let read else { return }
        var badges: [String: String] = [:], asking: Set<String> = []
        for (id, app, pid) in OpenApps.shared.processes {
            guard let key = make(nil, pid)?.takeRetainedValue() else { continue }
            // -2 stands for the session of this user.
            // Both in one question, because each one goes to another process.
            let answer = read(-2, key, Self.wanted)?.takeRetainedValue() as? [String: Any]
            let label = (answer?["StatusLabel"] as? [String: Any])?["label"] as? String
            if let label, !label.isEmpty { badges[id] = label }
            if (answer?["LSWantsAttention"] as? NSNumber)?.boolValue == true, !app.isActive { asking.insert(id) }
        }
        take(badges, asking)
    }

    /// Tells it only if something is different.
    func take(_ badges: [String: String], _ asking: Set<String>) {
        guard badges != self.badges || asking != self.asking else { return }
        let new = asking.subtracting(self.asking)
        self.badges = badges
        self.asking = asking
        NotificationCenter.default.post(name: .dockChanged, object: nil)
        if !new.isEmpty { NotificationCenter.default.post(name: .appAsks, object: new) }
    }
}

extension Notification.Name { static let appAsks = Notification.Name("AppAsks") }

/// Apple's way to show all windows of an app, or the desktop.
enum Expose {
    static func windowsOfFrontApp() {
        typealias Send = @convention(c) (CFString, Int32) -> Void
        guard let send = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSendNotification") else { return }
        unsafeBitCast(send, to: Send.self)("com.apple.expose.front.awake" as CFString, 0)
    }
}
