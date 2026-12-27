import AppKit
import DockCore

/// Which desktop the windows of an app open on, as in the menu of Apple's Dock.
/// macOS keeps an assignment only as long as the app runs, so it is made again at each start of the app.
enum Desktops {
    struct Desktop: Equatable { var id: UInt64, name: String, screen: String, isShown: Bool }
    enum Goal: Equatable { case none, every, one(String) }

    private static let light = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static func function<T>(_ name: String, _ type: T.Type) -> T? { dlsym(light, name).map { unsafeBitCast($0, to: T.self) } }
    private static let connection = function("SLSMainConnectionID", (@convention(c) () -> Int32).self)
    private static let list = function("SLSCopyManagedDisplaySpaces", (@convention(c) (Int32) -> Unmanaged<CFArray>?).self)
    private static let toOne = function("SLSProcessAssignToSpace", (@convention(c) (Int32, pid_t, UInt64) -> Int32).self)
    private static let toEvery = function("SLSProcessAssignToAllSpaces", (@convention(c) (Int32, pid_t) -> Int32).self)

    /// All desktops of all screens, without full-screen apps.
    static var all: [Desktop] {
        guard let connection, let list, let screens = list(connection())?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return read(screens)
    }

    static func read(_ screens: [[String: Any]]) -> [Desktop] {
        screens.flatMap { screen in
            let shown = ((screen["Current Space"] as? [String: Any])?["id64"] as? NSNumber)?.uint64Value
            return (screen["Spaces"] as? [[String: Any]] ?? []).compactMap { space -> Desktop? in
                guard (space["type"] as? NSNumber)?.intValue == 0, let id = (space["id64"] as? NSNumber)?.uint64Value else { return nil }
                return Desktop(id: id, name: space["uuid"] as? String ?? "", screen: screen["Display Identifier"] as? String ?? "", isShown: id == shown)
            }
        }
    }

    static func goal(of app: String) -> Goal {
        switch UserDefaults.standard.dictionary(forKey: "Desktops")?[app] as? String {
        case nil: .none
        case "every"?: .every
        // The first desktop of a Mac has an empty name.
        case let name?: .one(String(name.dropFirst(4)))
        }
    }

    static func assign(_ app: DockApp, to goal: Goal) {
        var all = UserDefaults.standard.dictionary(forKey: "Desktops") ?? [:]
        all[app.id] = switch goal { case .none: nil; case .every: "every"; case .one(let name): "one " + name }
        UserDefaults.standard.set(all, forKey: "Desktops")
        if let running = OpenApps.shared.running(app) { apply(goal, to: running.processIdentifier) }
    }

    /// Those that were open before this Dock and have a desktop of their own.
    static func waiting(_ apps: [NSRunningApplication]) -> [NSRunningApplication] { apps.filter { $0.bundleIdentifier.map(goal) ?? .none != .none } }

    static func started(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier, goal(of: id) != .none else { return }
        apply(goal(of: id), to: app.processIdentifier)
    }

    private static func apply(_ goal: Goal, to process: pid_t) {
        guard let connection, let toOne, let toEvery else { return }
        switch goal {
        case .none: _ = toOne(connection(), process, 0)
        case .every: _ = toEvery(connection(), process)
        // A desktop that was closed in the meantime counts as no assignment.
        case .one(let name): _ = toOne(connection(), process, all.first { $0.name == name }?.id ?? 0)
        }
    }

    /// The entries of the menu. With a single desktop there is nothing to choose, so Apple leaves them out too.
    static func entries(for app: DockApp) -> [NSMenuItem] {
        let all = all, goal = goal(of: app.id)
        guard all.count > 1, toOne != nil else { return [] }
        let screens = NSScreen.screens, here = screens.firstIndex { $0.frame.contains(NSEvent.mouseLocation) } ?? 0
        func shown(on screen: NSScreen) -> Desktop? {
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            let id = number.flatMap { CGDisplayCreateUUIDFromDisplayID($0)?.takeRetainedValue() }.map { CFUUIDCreateString(nil, $0) as String }
            // All screens share one desktop if the user has set it so. macOS then calls it "Main".
            return all.first { $0.isShown && $0.screen == id } ?? all.first { $0.isShown && $0.screen == "Main" }
        }
        var items: [NSMenuItem] = [.sectionHeader(title: text("Assign To")), actionItem(text("All Desktops"), isOn: goal == .every) { assign(app, to: .every) }]
        var known: Set<UInt64> = []
        for index in [here] + screens.indices.filter({ $0 != here }) {
            guard let desktop = shown(on: screens[index]), known.insert(desktop.id).inserted else { continue }
            let title = index == here ? text("This Desktop") : String(format: text("Desktop on Display %@"), "\(index + 1)")
            items.append(actionItem(title, isOn: goal == .one(desktop.name)) { assign(app, to: .one(desktop.name)) })
        }
        return items + [actionItem(text("None"), isOn: goal == .none) { assign(app, to: .none) }]
    }
}
