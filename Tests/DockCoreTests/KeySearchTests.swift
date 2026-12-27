import Testing
@testable import DockCore

struct KeySearchTests {
    @Test func lettersTypedQuicklyBelongTogether() {
        let names = ["Mail", "Music", "Émile", "Maps"]
        var search = KeySearch()
        #expect(search.type("m", at: 1, in: names) == 0)
        #expect(search.type("u", at: 1.5, in: names) == 1)
        #expect(search.type("x", at: 1.8, in: names) == nil)
        #expect(search.type("e", at: 5, in: names) == 2)
    }
}
