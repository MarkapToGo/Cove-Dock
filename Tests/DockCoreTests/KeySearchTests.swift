import Testing
@testable import DockCore

struct KeySearchTests {
    @Test func arrowsMoveThroughAFolder() {
        // Eight files in rows of three: 0 1 2, 3 4 5, 6 7.
        func go(_ way: ArrowStep, _ from: Int?) -> Int? { way.next(from: from, count: 8, columns: 3) }
        #expect(go(.down, nil) == 0 && go(.right, 0) == 1 && go(.down, 1) == 4 && go(.down, 4) == 7)
        #expect(go(.down, 5) == 7, "the last row is short")
        #expect(go(.down, 6) == 6 && go(.up, 1) == 1 && go(.left, 0) == 0 && go(.right, 7) == 7 && go(.up, 7) == 4)
        #expect(ArrowStep.up.next(from: 0, count: 4, columns: 1, isFan: true) == 1 && ArrowStep.down.next(from: 0, count: 4, columns: 1, isFan: true) == 0)
        #expect(ArrowStep.right.next(from: 1, count: 4, columns: 1) == 1 && ArrowStep.down.next(from: 3, count: 4, columns: 1) == 3)
        #expect(ArrowStep.down.next(from: nil, count: 0, columns: 3) == nil && ArrowStep.up.next(from: 9, count: 4, columns: 1) == 0)
    }

    @Test func lettersTypedQuicklyBelongTogether() {
        let names = ["Mail", "Music", "Émile", "Maps"]
        var search = KeySearch()
        #expect(search.type("m", at: 1, in: names) == 0)
        #expect(search.type("u", at: 1.5, in: names) == 1)
        #expect(search.type("x", at: 1.8, in: names) == nil)
        #expect(search.type("e", at: 5, in: names) == 2)
    }
}
