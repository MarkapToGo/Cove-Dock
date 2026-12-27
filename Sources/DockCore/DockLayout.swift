import CoreGraphics

/// Where each thing in the Dock is, along the Dock. Zero is the middle of the resting Dock.
public struct DockLayout: Equatable, Sendable {
    public enum Slot: Equatable, Sendable { case icon, separator }

    public struct Place: Equatable, Sendable {
        public var start: CGFloat, length: CGFloat
        /// The size of the icon. A separator keeps the size of the icons beside it at rest.
        public var size: CGFloat
        public var end: CGFloat { start + length }
        public var middle: CGFloat { start + length / 2 }
    }

    public private(set) var tile: CGFloat
    /// The size of the icon under the pointer.
    public var largest: CGFloat

    public init(tile: CGFloat, largest: CGFloat) { self.tile = tile; self.largest = max(tile, largest) }

    // All of this was measured on Apple's Dock (macOS 27.4) at nineteen sizes. Its spaces change in steps, not evenly.

    /// Space between two icons.
    public var gap: CGFloat { tile < 48 ? 2 : tile < 128 ? 4 : 6 }
    /// Above and below the icons.
    public var padding: CGFloat { tile < 48 ? 7 : tile < 128 ? 10 : 11 }
    /// Before the first and after the last icon.
    public var side: CGFloat { tile < 32 ? 7 : tile < 48 ? 4 : tile < 128 ? 9 : 10 }
    public var radius: CGFloat { tile < 32 ? 11 : tile < 48 ? 14 : tile < 60 ? 21 : tile < 128 ? 27 : 47 }
    public var thickness: CGFloat { tile + 2 * padding }
    public var dot: CGFloat { tile < 32 ? 3 : 4 }
    /// How long the line of a separator is.
    public var line: CGFloat { (tile * 0.8 + 10).rounded() }

    /// The largest icons with which everything still fits, as in Apple's Dock.
    /// Next to the edges of the screen they also grow less, so that no icon is pushed off it.
    public func fitting(_ slots: [Slot], in length: CGFloat) -> DockLayout {
        var layout = self
        while layout.tile > 16, layout.length(of: slots) > length - 120 { layout.tile -= 1 }
        let free = max(0, (length - 8 - layout.length(of: slots)) / 2)
        layout.largest = min(largest, layout.tile + free * 2 * sin(.pi / 12))
        return layout
    }

    public func length(of slots: [Slot]) -> CGFloat { slots.reduce(0) { $0 + length($1) } + 2 * side }

    private func length(_ slot: Slot) -> CGFloat { slot == .icon ? tile + gap : 2 * (tile * 0.21).rounded() + gap }

    /// `presence` goes from 0 to 1 while something appears or leaves.
    public func resting(_ slots: [Slot], presence: [CGFloat]? = nil) -> [Place] {
        let lengths = slots.indices.map { length(slots[$0]) * (presence?[$0] ?? 1) }
        var at = -lengths.reduce(0, +) / 2
        return slots.indices.map { index in
            defer { at += lengths[index] }
            return Place(start: at, length: lengths[index], size: tile * (presence?[index] ?? 1))
        }
    }

    /// Three icons to each side of the pointer grow. Everything is pushed away from the pointer along a sine, so
    /// whatever is further away moves by the same amount and both ends of the Dock stand still. Exactly as in Apple's Dock.
    /// `strength` goes from 0 (resting) to 1.
    public func places(_ slots: [Slot], presence: [CGFloat]? = nil, pointer: CGFloat?, strength: CGFloat) -> [Place] {
        let resting = resting(slots, presence: presence)
        guard let pointer, strength > 0, largest > tile else { return resting }
        let range = 3 * (tile + gap), push = (largest - tile) / (2 * sin(.pi / 12)) * strength
        func moved(_ point: CGFloat) -> CGFloat { point + push * sin(min(max((point - pointer) / range, -1), 1) * .pi / 2) }
        return zip(slots, resting).map { slot, place in
            let start = moved(place.start), length = moved(place.end) - start
            return Place(start: start, length: length, size: place.size + (slot == .icon ? length - place.length : 0))
        }
    }
}
