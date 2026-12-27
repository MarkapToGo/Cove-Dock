import Foundation

public struct DockApp: Equatable, Hashable, Codable, Sendable {
    public var id: String, path: String
    public init(id: String, path: String) { self.id = id; self.path = path }

    /// A running program that is no app of its own: one without a package, as many started by Java, or the second copy of an app.
    /// It is in the Dock only while it runs.
    public init(process: Int32, path: String) { self.init(id: "process.\(process)", path: path) }
    public var process: Int32? { id.hasPrefix("process.") ? Int32(id.dropFirst(8)) : nil }
}

/// A window that was shrunk into the Dock.
public struct DockWindow: Equatable, Hashable, Sendable {
    public var app: DockApp, id: Int, title: String
    public init(app: DockApp, id: Int, title: String) { self.app = app; self.id = id; self.title = title }
    public static func == (one: Self, other: Self) -> Bool { one.id == other.id && one.app == other.app }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// In the order in which they were shrunk, new ones last, all with the title they have now.
    public static func following(_ before: [Self], now: [Self]) -> [Self] {
        before.compactMap { old in now.first { $0 == old } } + now.filter { !before.contains($0) }
    }
}

/// One thing in the Dock, from left to right.
public enum DockEntry: Equatable, Hashable, Sendable {
    case app(DockApp), folder(String), window(DockWindow), trash
    /// A connected drive, by its path.
    case drive(String)
    /// Counted, so that two separators are two different things.
    case separator(Int)

    public var isSeparator: Bool { if case .separator = self { true } else { false } }
    /// What the user can move to another place or drag out of the Dock.
    public var isMovable: Bool { switch self { case .app(let app): app.process == nil; case .folder: true; default: false } }
    public var app: DockApp? { if case .app(let app) = self { app } else { nil } }

    /// Finder runs all the time but has no place here. Neither has this Dock itself.
    public static let left = ["com.apple.finder", "app.cove.Dock"]

    /// Apple's order: apps the user keeps, other open ones, folders, windows and the Trash. Drives come after the folders.
    /// Only with recent apps switched on do the others get a part of their own.
    public static func arrange(kept: [DockApp], open: [DockApp], recent: [DockApp] = [], showsRecent: Bool = false, folders: [String], drives: [String] = [], windows: [DockWindow] = []) -> [DockEntry] {
        var seen = Set(left)
        var entries = kept.filter { seen.insert($0.id).inserted }.map(DockEntry.app)
        let others = open.filter { seen.insert($0.id).inserted }
        let closed = showsRecent ? Array(recent.filter { seen.insert($0.id).inserted }.prefix(max(0, 3 - others.count))) : []
        if showsRecent, !entries.isEmpty, !(others + closed).isEmpty { entries.append(.separator(0)) }
        entries += (closed + others).map(DockEntry.app)
        if !entries.isEmpty { entries.append(.separator(1)) }
        // Each folder once: two equal entries could not be told apart.
        var known: Set<String> = []
        return entries + folders.filter { known.insert($0).inserted }.map(DockEntry.folder) + drives.map(DockEntry.drive) + windows.map(DockEntry.window) + [.trash]
    }

    /// Where something may go: apps to the apps, folders to the folders. `index` counts the entries without the moved one.
    public static func allowed(_ index: Int, for entry: DockEntry, in entries: [DockEntry]) -> Int {
        let middle = entries.firstIndex(of: .separator(1))
        if case .folder = entry {
            let first = middle.map { $0 + 1 } ?? 0
            let last = entries.dropFirst(first).firstIndex { if case .folder = $0 { false } else { true } } ?? entries.count
            return min(max(index, first), last)
        }
        return min(max(index, 0), middle ?? entries.firstIndex { $0.app == nil && !$0.isSeparator } ?? entries.count)
    }

    /// What the user keeps after something was put down. An app that was only open is kept from then on, as in Apple's Dock.
    public static func kept(after moved: DockEntry, in entries: [DockEntry], before: [DockApp]) -> [DockApp] {
        guard let app = moved.app else { return before }
        let ids = Set(before.map(\.id)).union([app.id])
        let shown = entries.compactMap(\.app).filter { ids.contains($0.id) }
        // Apps that are not there right now, for example on a drive that is not connected, stay in the list.
        return shown + before.filter { app in !shown.contains { $0.id == app.id } }
    }
}

public enum DockSide: String, CaseIterable, Sendable { case left, bottom, right }

/// What the user set for Apple's Dock. It is only read, never changed.
public struct AppleDock: Sendable {
    public var apps: [DockApp], folders: [String]
    public var tile: Double, largest: Double, isGrowing: Bool, isHiding: Bool, side: DockSide, showsRecent: Bool, showsDots: Bool, jumps: Bool, minimizesIntoApp: Bool

    public init(_ settings: [String: Any]) {
        func tiles(_ key: String) -> [[String: Any]] { (settings[key] as? [[String: Any]] ?? []).compactMap { $0["tile-data"] as? [String: Any] } }
        func path(_ tile: [String: Any]) -> String? {
            guard let address = (tile["file-data"] as? [String: Any])?["_CFURLString"] as? String else { return nil }
            return address.hasPrefix("file://") ? URL(string: address)?.path(percentEncoded: false).trimmed : address.trimmed
        }
        apps = tiles("persistent-apps").compactMap { tile in
            guard let id = tile["bundle-identifier"] as? String, let path = path(tile) else { return nil }
            return DockApp(id: id, path: path)
        }
        folders = tiles("persistent-others").compactMap(path)
        func number(_ key: String) -> Double? { (settings[key] as? NSNumber)?.doubleValue }
        tile = min(max(number("tilesize") ?? 48, 24), 128)
        isGrowing = number("magnification") == 1
        // A "large" size below the normal one means that it was never set.
        largest = number("largesize").flatMap { $0 > (number("tilesize") ?? 48) ? min($0, 160) : nil } ?? min(tile * 1.6, 160)
        isHiding = number("autohide") == 1
        side = DockSide(rawValue: settings["orientation"] as? String ?? "") ?? .bottom
        showsRecent = number("show-recents") != 0
        showsDots = number("show-process-indicators") != 0
        jumps = number("launchanim") != 0
        minimizesIntoApp = number("minimize-to-application") == 1
    }
}

private extension String {
    var trimmed: String { count > 1 && hasSuffix("/") ? String(dropLast()) : self }
}
