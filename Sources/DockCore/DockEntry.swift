import Foundation

public struct DockApp: Equatable, Hashable, Codable, Sendable {
    public var id: String, path: String
    public init(id: String, path: String) { self.id = id; self.path = path }
}

/// One thing in the Dock, from left to right.
public enum DockEntry: Equatable, Hashable, Sendable {
    case app(DockApp), folder(String), trash
    /// Counted, so that two separators are two different things.
    case separator(Int)

    public var isSeparator: Bool { if case .separator = self { true } else { false } }

    /// Finder runs all the time but has no place here. Neither has this Dock itself.
    public static let left = ["com.apple.finder", "app.cove.Dock"]

    /// Apps the user keeps, then other open ones, then folders and the Trash.
    public static func arrange(kept: [DockApp], open: [DockApp], folders: [String]) -> [DockEntry] {
        var seen = Set(left)
        let kept = kept.filter { seen.insert($0.id).inserted }
        let others = open.filter { seen.insert($0.id).inserted }
        var entries = kept.map(DockEntry.app)
        if !kept.isEmpty, !others.isEmpty { entries.append(.separator(0)) }
        entries += others.map(DockEntry.app)
        if !entries.isEmpty { entries.append(.separator(1)) }
        return entries + folders.map(DockEntry.folder) + [.trash]
    }
}

/// What the user set for Apple's Dock. It is only read, never changed.
public struct AppleDock: Sendable {
    public var apps: [DockApp], folders: [String]
    public var tile: Double, largest: Double, isGrowing: Bool, isHiding: Bool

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
    }
}

private extension String {
    var trimmed: String { count > 1 && hasSuffix("/") ? String(dropLast()) : self }
}
