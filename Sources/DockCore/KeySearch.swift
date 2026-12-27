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
