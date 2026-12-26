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

    /// Space between two icons, and between the icons and the edge of the Dock. Measured on Apple's Dock, as is the space around a separator.
    public var gap: CGFloat { (tile * 0.053).rounded() }
    public var padding: CGFloat { (tile * 0.12).rounded() }
    public var thickness: CGFloat { tile + 2 * padding }
    /// The largest icons with which everything still fits, as in Apple's Dock.
    public func fitting(_ slots: [Slot], in length: CGFloat) -> DockLayout {
        var layout = self
        while layout.tile > 16, layout.length(of: slots) > length { layout.tile -= 1 }
        return layout
    }

    public func length(of slots: [Slot]) -> CGFloat { slots.reduce(0) { $0 + length($1) } + 2 * padding }

    public var radius: CGFloat { (thickness * 0.3).rounded() }

    private func length(_ slot: Slot) -> CGFloat { slot == .icon ? tile + gap : (tile * 0.5).rounded() }

    /// `presence` goes from 0 to 1 while something appears or leaves.
    public func resting(_ slots: [Slot], presence: [CGFloat]? = nil) -> [Place] {
        let lengths = slots.indices.map { length(slots[$0]) * (presence?[$0] ?? 1) }
        var at = -lengths.reduce(0, +) / 2
        return slots.indices.map { index in
            defer { at += lengths[index] }
            return Place(start: at, length: lengths[index], size: tile * (presence?[index] ?? 1))
        }
    }

    /// The icons grow around the pointer, and what is under the pointer stays there. `strength` goes from 0 (resting) to 1.
    public func places(_ slots: [Slot], presence: [CGFloat]? = nil, pointer: CGFloat?, strength: CGFloat) -> [Place] {
        let resting = resting(slots, presence: presence)
        guard let pointer, strength > 0, largest > tile, let first = resting.first, let last = resting.last else { return resting }
        let point = min(max(pointer, first.start), last.end)
        let range = 3 * (tile + gap)
        var places = zip(slots, resting).map { slot, place in
            var place = place
            let distance = abs(place.middle - point)
            if slot == .icon, distance < range {
                let extra = (largest - tile) * strength * (1 + cos(.pi * distance / range)) / 2 * (place.size / tile)
                place.size += extra
                place.length += extra
            }
            return place
        }
        let under = resting.firstIndex { point <= $0.end } ?? resting.count - 1
        let share = resting[under].length > 0 ? (point - resting[under].start) / resting[under].length : 0
        places[under].start = point - share * places[under].length
        for index in places.indices.dropFirst(under + 1) { places[index].start = places[index - 1].end }
        for index in places.indices.prefix(under).reversed() { places[index].start = places[index + 1].start - places[index].length }
        return places
    }
}
