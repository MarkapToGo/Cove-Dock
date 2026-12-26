import Foundation

/// On which screens a Dock can stand, as in Apple's Dock: only at an edge behind which there is no other screen.
/// Otherwise it would come out each time the pointer goes from one screen to the next.
public enum Edges {
    /// The screen behind this edge, seen from its middle. Frames count from the lower left corner, as macOS does.
    static func neighbor(of index: Int, in screens: [CGRect], at side: DockSide) -> Int? {
        let screen = screens[index]
        let beyond = switch side {
        case .bottom: CGPoint(x: screen.midX, y: screen.minY - 2)
        case .left: CGPoint(x: screen.minX - 2, y: screen.midY)
        case .right: CGPoint(x: screen.maxX + 2, y: screen.midY)
        }
        return screens.indices.first { $0 != index && screens[$0].contains(beyond) }
    }

    /// All of them, or the one that belongs to the main screen, which comes first.
    public static func standing(_ screens: [CGRect], at side: DockSide, onAll: Bool) -> [Int] {
        guard !screens.isEmpty else { return [] }
        let free = screens.indices.filter { neighbor(of: $0, in: screens, at: side) == nil }
        if onAll { return free.isEmpty ? [0] : free }
        // From the main screen on to the last one in this direction.
        var index = 0, seen: Set<Int> = [0]
        while let next = neighbor(of: index, in: screens, at: side), seen.insert(next).inserted { index = next }
        return [index]
    }
}
