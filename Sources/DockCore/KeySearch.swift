import Foundation

/// Typing the start of a name selects it, as in Apple's Dock. Letters typed quickly belong together.
public struct KeySearch: Sendable {
    private var typed = "", last = -Double.infinity
    public init() {}

    /// The number of the name to select. Without a match the selection stays.
    public mutating func type(_ letters: String, at time: Double, in names: [String]) -> Int? {
        typed = time - last > 1 ? letters : typed + letters
        last = time
        return names.firstIndex { $0.range(of: typed, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil }
    }
}

/// Which file the arrow keys lead to in an open folder.
public enum ArrowStep: Sendable {
    case left, right, up, down

    /// The files lie in rows of `columns`, in a fan from the bottom to the top. The first key selects the first file, and at the edges the selection stays.
    public func next(from index: Int?, count: Int, columns: Int, isFan: Bool = false) -> Int? {
        guard count > 0 else { return nil }
        guard let index, index < count else { return 0 }
        let step = switch self {
        case .left: columns > 1 ? -1 : 0
        case .right: columns > 1 ? 1 : 0
        case .up: isFan ? 1 : -columns
        case .down: isFan ? -1 : columns
        }
        let new = index + step
        // Down from the row before the last one, which may be short.
        if self == .down, !isFan, new >= count, new / columns == (count - 1) / columns { return count - 1 }
        return (0..<count).contains(new) ? new : index
    }
}
