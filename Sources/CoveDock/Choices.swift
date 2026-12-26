import AppKit
import DockCore

/// What the user chose for this Dock. The first time it starts out like Apple's.
enum Choices {
    private static var store: UserDefaults { .standard }

    static var apple: AppleDock { AppleDock(UserDefaults(suiteName: "com.apple.dock")?.dictionaryRepresentation() ?? [:]) }

    static func prepare() { if store.data(forKey: "Kept") == nil { copyApple() } }

    static func copyApple() {
        let apple = apple
        store.set(apple.tile, forKey: "Tile")
        store.set(apple.isGrowing, forKey: "Grows")
        store.set(apple.isHiding, forKey: "Hides")
        folders = apple.folders.isEmpty ? [URL.downloadsDirectory.path(percentEncoded: false)] : apple.folders
        kept = apple.apps
        NotificationCenter.default.post(name: .choicesChanged, object: nil)
    }

    static var kept: [DockApp] {
        get { store.data(forKey: "Kept").flatMap { try? JSONDecoder().decode([DockApp].self, from: $0) } ?? [] }
        set { store.set(try? JSONEncoder().encode(newValue), forKey: "Kept"); NotificationCenter.default.post(name: .dockChanged, object: nil) }
    }
    static var folders: [String] {
        get { store.stringArray(forKey: "Folders") ?? [] }
        set { store.set(newValue, forKey: "Folders") }
    }
    static var tile: CGFloat {
        get { min(max(store.double(forKey: "Tile"), 32), 110) }
        set { change("Tile", Double(newValue)) }
    }
    static var grows: Bool { get { store.bool(forKey: "Grows") } set { change("Grows", newValue) } }
    static var hides: Bool { get { store.bool(forKey: "Hides") } set { change("Hides", newValue) } }
    static var everyScreen: Bool { get { store.object(forKey: "EveryScreen") as? Bool ?? true } set { change("EveryScreen", newValue) } }

    static var layout: DockLayout { DockLayout(tile: tile, largest: grows ? min(tile * 1.6, 150) : tile) }

    private static func change(_ key: String, _ value: Any) {
        store.set(value, forKey: key)
        NotificationCenter.default.post(name: .choicesChanged, object: nil)
    }
}
