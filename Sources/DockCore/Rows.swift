import CoreGraphics

/// How pictures of different widths are spread over rows of about the same length.
public enum Rows {
    /// Wide enough for the four buttons on a picture.
    static let narrowest: CGFloat = 96

    /// The size of a picture in its true shape. Very flat and very narrow windows get some empty space instead of a tiny picture.
    public static func size(of window: CGSize?, height: CGFloat) -> CGSize {
        guard let window, window.width > 0, window.height > 0 else { return CGSize(width: height * 1.6, height: height) }
        return CGSize(width: min(max(window.width / window.height * height, height * 0.75, narrowest), height * 2).rounded(), height: height)
    }

    /// The numbers of the pictures in each row, in their order. A picture wider than the room gets a row of its own.
    public static func fill(_ widths: [CGFloat], gap: CGFloat, room: CGFloat) -> [[Int]] {
        func rows(within room: CGFloat) -> [[Int]] {
            var rows: [[Int]] = [], used: CGFloat = 0
            for (index, width) in widths.enumerated() {
                if rows.isEmpty || used + gap + width > room { rows.append([index]); used = width } else { rows[rows.count - 1].append(index); used += gap + width }
            }
            return rows
        }
        let first = rows(within: room)
        guard first.count > 1 else { return first }
        // As narrow as it can be with the same number of rows, so that no single picture is left over for the last one.
        var low = widths.max() ?? 0, high = room
        while high - low > 4 { let middle = (low + high) / 2; if rows(within: middle).count > first.count { low = middle } else { high = middle } }
        return rows(within: high)
    }
}
