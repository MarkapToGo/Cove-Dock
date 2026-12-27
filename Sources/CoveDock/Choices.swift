import AppKit
import DockCore

/// What the user chose for this Dock. The first time it starts out like Apple's.
enum Choices {
    /// The names under which the choices are stored. The settings window uses them too.
    static let tileKey = "Tile", largestKey = "Largest", growsKey = "Grows", sideKey = "Side", hidesKey = "Hides", jumpsKey = "Jumps", dotsKey = "Dots"
    static let recentKey = "Recent", everyScreenKey = "EveryScreen", intoAppKey = "MinimizesIntoApp", previewsKey = "Previews"
    static let peekKey = "Peeks", previewHeightKey = "PreviewHeight", menuIconKey = "MenuIcon", menuIconStyleKey = "MenuIconStyle"
    static let drivesKey = "Drives", clickAgainKey = "ClickMinimizes", ownScreenKey = "OwnScreenOnly", ownIconsKey = "OwnIcons", roundKey = "RoundIcons"
    static let sizes: ClosedRange<Double> = 16...128

    private static var store: UserDefaults { .standard }

    static var apple: AppleDock { AppleDock(UserDefaults(suiteName: "com.apple.dock")?.dictionaryRepresentation() ?? [:]) }

    /// Tells whether this is the very first start.
    @discardableResult static func prepare() -> Bool {
        store.register(defaults: [jumpsKey: true, dotsKey: true, everyScreenKey: true, previewsKey: true, peekKey: true, menuIconKey: true, drivesKey: true, Updater.setting: true, previewHeightKey: 130.0, sideKey: DockSide.bottom.rawValue, tileKey: 64.0, largestKey: 100.0])
        guard store.data(forKey: "Kept") == nil else { return false }
        copyApple()
        return true
    }

    /// 0 shows only the titles.
    static var previewHeight: CGFloat { let height = store.double(forKey: previewHeightKey); return height == 0 ? 0 : min(max(height, 80), 240) }

    static func copyApple() {
        let apple = apple
        store.set(apple.tile, forKey: tileKey)
        store.set(min(apple.largest, sizes.upperBound), forKey: largestKey)
        store.set(apple.isGrowing, forKey: growsKey)
        store.set(AppleDockKeeper.isHidden ? AppleDockKeeper.wasHiding : apple.isHiding, forKey: hidesKey)
        store.set(apple.side.rawValue, forKey: sideKey)
        store.set(apple.showsRecent, forKey: recentKey)
        store.set(apple.showsDots, forKey: dotsKey)
        store.set(apple.jumps, forKey: jumpsKey)
        store.set(apple.minimizesIntoApp, forKey: intoAppKey)
        folders = apple.folders.isEmpty ? [URL.downloadsDirectory.path(percentEncoded: false)] : apple.folders
        kept = apple.apps
        changed()
    }

    static func changed() { NotificationCenter.default.post(name: .choicesChanged, object: nil) }

    static var kept: [DockApp] {
        get { store.data(forKey: "Kept").flatMap { try? JSONDecoder().decode([DockApp].self, from: $0) } ?? [] }
        set { store.set(try? JSONEncoder().encode(newValue), forKey: "Kept"); NotificationCenter.default.post(name: .dockChanged, object: nil) }
    }
    static var recent: [DockApp] {
        get { store.data(forKey: "RecentApps").flatMap { try? JSONDecoder().decode([DockApp].self, from: $0) } ?? [] }
        set { store.set(try? JSONEncoder().encode(Array(newValue.prefix(12))), forKey: "RecentApps") }
    }
    static var folders: [String] {
        // Apple writes a slash at the end of a folder. Without it, the same folder is always the same text and never stands here twice.
        get { (store.stringArray(forKey: "Folders") ?? []).map { $0.count > 1 && $0.hasSuffix("/") ? String($0.dropLast()) : $0 } }
        set { store.set(newValue, forKey: "Folders"); NotificationCenter.default.post(name: .dockChanged, object: nil) }
    }

    /// Drives that the user doesn't want in the Dock.
    static var hiddenDrives: [String] {
        get { store.stringArray(forKey: "HiddenDrives") ?? [] }
        set { store.set(newValue, forKey: "HiddenDrives"); NotificationCenter.default.post(name: .dockChanged, object: nil) }
    }

    static var tile: CGFloat {
        get { min(max(store.double(forKey: tileKey), sizes.lowerBound), sizes.upperBound) }
        set { store.set(min(max(Double(newValue), sizes.lowerBound), sizes.upperBound), forKey: tileKey); changed() }
    }
    static var side: DockSide {
        get { DockSide(rawValue: store.string(forKey: sideKey) ?? "") ?? .bottom }
        set { store.set(newValue.rawValue, forKey: sideKey); changed() }
    }
    static func isOn(_ key: String) -> Bool { store.bool(forKey: key) }
    static func toggle(_ key: String) { store.set(!isOn(key), forKey: key); changed() }

    static var layout: DockLayout { DockLayout(tile: tile, largest: min(max(store.double(forKey: largestKey), grownSizes(tile).lowerBound), sizes.upperBound)) }

    /// How large icons can get under the pointer. Even the smallest choice is one that can be seen.
    static func grownSizes(_ tile: Double) -> ClosedRange<Double> { min(max(tile, sizes.lowerBound) * 1.25, sizes.upperBound - 1)...sizes.upperBound }

    /// How a folder opens, and in which order. Each folder has its own.
    enum FolderView: String, CaseIterable { case automatic, fan, grid, list }
    enum FolderLook: String, CaseIterable { case folder, stack }
    enum FolderOrder: String, CaseIterable { case name, added, modified, created, kind }
    static func view(of folder: String) -> FolderView { FolderView(rawValue: store.dictionary(forKey: "FolderViews")?[folder] as? String ?? "") ?? .automatic }
    static func look(of folder: String) -> FolderLook { FolderLook(rawValue: store.dictionary(forKey: "FolderLooks")?[folder] as? String ?? "") ?? .folder }
    static func order(of folder: String) -> FolderOrder { FolderOrder(rawValue: store.dictionary(forKey: "FolderOrders")?[folder] as? String ?? "") ?? .added }
    static func set(_ view: FolderView, for folder: String) { store.set((store.dictionary(forKey: "FolderViews") ?? [:]).merging([folder: view.rawValue]) { $1 }, forKey: "FolderViews") }
    static func set(_ look: FolderLook, for folder: String) { store.set((store.dictionary(forKey: "FolderLooks") ?? [:]).merging([folder: look.rawValue]) { $1 }, forKey: "FolderLooks"); changed() }
    static func set(_ order: FolderOrder, for folder: String) { store.set((store.dictionary(forKey: "FolderOrders") ?? [:]).merging([folder: order.rawValue]) { $1 }, forKey: "FolderOrders") }
}
