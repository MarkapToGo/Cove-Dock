import CoreGraphics
import Testing
@testable import DockCore

struct LayoutTests {
    private let layout = DockLayout(tile: 70, largest: 120)
    private let slots: [DockLayout.Slot] = [.icon, .icon, .icon, .icon, .separator, .icon, .icon]

    @Test func restsInTheMiddle() {
        let places = layout.resting(slots)
        #expect(abs(places.first!.start + places.last!.end) < 0.01)
        #expect(places.allSatisfy { $0.size == 70 })
        #expect(layout.places(slots, pointer: 0, strength: 0) == places)
        #expect(layout.places(slots, pointer: nil, strength: 1) == places)
    }

    @Test func theIconUnderThePointerIsTheLargest() {
        let resting = layout.resting(slots)
        let places = layout.places(slots, pointer: resting[2].middle, strength: 1)
        #expect(abs(places[2].size - 120) < 0.01)
        #expect(places[1].size < 120 && places[1].size > places[0].size && places[0].size > 70)
        #expect(abs(places[2].middle - resting[2].middle) < 0.01, "it stays under the pointer")
    }

    @Test func nothingOverlapsOrJumps() {
        let resting = layout.resting(slots)
        var last: [DockLayout.Place]?
        for pointer in stride(from: resting.first!.start - 30, through: resting.last!.end + 30, by: 0.5) {
            let places = layout.places(slots, pointer: pointer, strength: 1)
            for (one, next) in zip(places, places.dropFirst()) { #expect(abs(one.end - next.start) < 0.01) }
            if let last { for (old, new) in zip(last, places) { #expect(abs(old.start - new.start) < 3, "no jump at \(pointer)") } }
            last = places
        }
    }

    @Test func emptyDockIsFine() { #expect(layout.places([], pointer: 3, strength: 1).isEmpty) }
}

struct EntryTests {
    private func app(_ id: String) -> DockApp { DockApp(id: id, path: "/Applications/\(id).app") }

    @Test func finderIsGoneAndNothingShowsTwice() {
        let entries = DockEntry.arrange(kept: [app("cove"), app("music")], open: [app("com.apple.finder"), app("music"), app("terminal"), app("app.cove.Dock")], folders: ["/d"])
        #expect(entries == [.app(app("cove")), .app(app("music")), .separator(0), .app(app("terminal")), .separator(1), .folder("/d"), .trash])
    }

    @Test func noSeparatorWithoutNeed() {
        #expect(DockEntry.arrange(kept: [app("a")], open: [app("a")], folders: []) == [.app(app("a")), .separator(1), .trash])
        #expect(DockEntry.arrange(kept: [], open: [], folders: []) == [.trash])
    }

    @Test func readsApplesSettings() {
        let tile: [String: Any] = ["tile-data": ["bundle-identifier": "x.y", "file-data": ["_CFURLString": "file:///Applications/Mein%20Programm.app/"]]]
        let dock = AppleDock(["persistent-apps": [tile, ["tile-type": "spacer-tile"]], "tilesize": 70, "largesize": 16, "autohide": 1, "magnification": 0])
        #expect(dock.apps == [DockApp(id: "x.y", path: "/Applications/Mein Programm.app")])
        #expect(dock.tile == 70 && dock.largest == 112 && dock.isHiding && !dock.isGrowing)
        #expect(AppleDock([:]).tile == 48)
    }
}
