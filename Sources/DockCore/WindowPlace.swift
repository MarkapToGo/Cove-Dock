import CoreGraphics

/// Where a window can be sent from its preview.
public enum WindowPlace: CaseIterable, Sendable {
    case all, left, right

    /// `area` is the free part of the screen.
    public func frame(in area: CGRect) -> CGRect {
        let half = (area.width / 2).rounded(.down)
        return switch self {
        case .all: area
        case .left: CGRect(x: area.minX, y: area.minY, width: half, height: area.height)
        case .right: CGRect(x: area.minX + half, y: area.minY, width: area.width - half, height: area.height)
        }
    }
}

/// Two fingers on a preview: away from the Dock makes the window large, towards it puts it into the Dock.
public struct Swipe: Sendable {
    public enum Way: Sendable { case away, towards }
    private var x: CGFloat = 0, y: CGFloat = 0, isDone = false

    public init() {}

    /// `x` and `y` are how far the fingers went, to the right and up. Tells the way once for each swipe.
    public mutating func move(x: CGFloat, y: CGFloat, side: DockSide) -> Way? {
        self.x += x
        self.y += y
        let (along, across) = side == .bottom ? (self.x, self.y) : (self.y, side == .left ? self.x : -self.x)
        guard !isDone, abs(across) > 40, abs(across) > abs(along) * 1.5 else { return nil }
        isDone = true
        return across > 0 ? .away : .towards
    }
}
