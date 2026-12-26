import CoreGraphics
import Testing
@testable import DockCore

struct RowsTests {
    @Test func everyPictureIsThereOnceAndInOrder() {
        for count in 0...30 {
            let widths = (0..<count).map { CGFloat(100 + $0 * 37 % 160) }, rows = Rows.fill(widths, gap: 6, room: 900)
            #expect(rows.flatMap { $0 } == Array(0..<count))
            for row in rows { #expect(row.map { widths[$0] }.reduce(0, +) + CGFloat(row.count - 1) * 6 <= 900) }
        }
    }

    @Test func rowsAreAboutEquallyLong() {
        #expect(Rows.fill(Array(repeating: 200, count: 5), gap: 0, room: 850) == [[0, 1, 2], [3, 4]])
    }

    @Test func aPictureWiderThanTheRoomGetsItsOwnRow() {
        #expect(Rows.fill([300, 100], gap: 6, room: 200) == [[0], [1]])
    }

    @Test func picturesKeepTheShapeOfTheirWindow() {
        #expect(Rows.size(of: CGSize(width: 1600, height: 1000), height: 100) == CGSize(width: 160, height: 100))
        #expect(Rows.size(of: CGSize(width: 100, height: 1000), height: 100).width == Rows.narrowest)
        #expect(Rows.size(of: CGSize(width: 100, height: 1000), height: 200).width == 150)
        #expect(Rows.size(of: CGSize(width: 5000, height: 100), height: 100).width == 200)
        #expect(Rows.size(of: nil, height: 100).width == 160)
    }
}
