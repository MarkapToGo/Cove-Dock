import CoreGraphics
import Testing
@testable import DockCore

struct WindowPlaceTests {
    @Test func halvesFillTheAreaWithoutAGap() {
        let area = CGRect(x: -1921, y: 25, width: 1921, height: 1000), left = WindowPlace.left.frame(in: area), right = WindowPlace.right.frame(in: area)
        #expect(left.maxX == right.minX && left.union(right) == area)
        #expect(WindowPlace.all.frame(in: area) == area)
    }

    @Test func aSwipeCountsOnceAndOnlyStraight() {
        var swipe = Swipe()
        #expect(swipe.move(x: 0, y: 30, side: .bottom) == nil)
        #expect(swipe.move(x: 0, y: 30, side: .bottom) == .away)
        #expect(swipe.move(x: 0, y: 60, side: .bottom) == nil)
        var slanted = Swipe()
        #expect(slanted.move(x: 60, y: 60, side: .bottom) == nil)
        var down = Swipe(), left = Swipe(), right = Swipe()
        #expect(down.move(x: 0, y: -50, side: .bottom) == .towards)
        #expect(left.move(x: 50, y: 0, side: .left) == .away)
        #expect(right.move(x: 50, y: 0, side: .right) == .towards)
    }
}
