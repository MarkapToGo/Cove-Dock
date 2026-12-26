import AppKit

/// The numbers on the icons, and which apps ask for attention. macOS keeps both with its list of open apps, but has no
/// public way to read them. If a later macOS takes these functions away, there are no numbers, and everything else still works.
final class Signals {
    static let shared = Signals()

    private typealias Make = @convention(c) (CFAllocator?, pid_t) -> Unmanaged<CFTypeRef>?
    private typealias Read = @convention(c) (Int32, CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?

    private(set) var badges: [String: String] = [:]
    private(set) var asking: Set<String> = []
    private var timer: Timer?
    private let make: Make?, read: Read?

    private init() {
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2)
        make = dlsym(everywhere, "_LSASNCreateWithPid").map { unsafeBitCast($0, to: Make.self) }
        read = dlsym(everywhere, "_LSCopyApplicationInformationItem").map { unsafeBitCast($0, to: Read.self) }
    }

    func start() {
        guard make != nil, read != nil, timer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { _ in MainActor.assumeIsolated { Signals.shared.update() } }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        update()
    }

    func update() {
        guard let make, let read else { return }
        var badges: [String: String] = [:], asking: Set<String> = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, let key = make(nil, app.processIdentifier)?.takeRetainedValue() else { continue }
            // -2 stands for the session of this user.
            let label = (read(-2, key, "StatusLabel" as CFString)?.takeRetainedValue() as? [String: Any])?["label"] as? String
            if let label, !label.isEmpty { badges[id] = label }
            if !app.isActive, (read(-2, key, "LSWantsAttention" as CFString)?.takeRetainedValue() as? NSNumber)?.boolValue == true { asking.insert(id) }
        }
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
