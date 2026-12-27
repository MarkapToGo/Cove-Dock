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

    /// Apple's Dock on a screen 1080 high with a menu bar of 30: icons of 128 or 90 become 75, and the Dock 923 long.
    @Test(arguments: [128.0, 90]) func shrinksLikeApplesDock(tile: Double) {
        let slots = Array(repeating: DockLayout.Slot.icon, count: 10) + [.separator, .icon]
        let layout = DockLayout(tile: tile, largest: 128).fitting(slots, in: 1050)
        #expect(layout.tile == 75)
        #expect(abs(layout.length(of: slots) - 923) <= 2)
        // Where there is room nothing shrinks.
        #expect(DockLayout(tile: 70, largest: 128).fitting(slots, in: 2560).tile == 70)
    }

    /// Filmed on Apple's Dock with eleven apps and the Trash, 70 large, growing to 100: pointer, left end, right end, middles of the apps.
    @Test(arguments: [
        (0.0, -529.0, 528.0, [-482, -408, -334, -257.5, -171.5, -74, 29, 129, 220.5, 300, 374]),
        (-186, -529, 528, [-481.5, -401, -309, -208, -105.5, -8, 76, 152, 226, 300, 374]), (200, -529, 528, [-482, -407.5, -333.5, -260, -185.5, -112, -33.5, 56, 155.5, 259.5, 357.5]),
        (-433, -481, 528, []), (-362, -507, 528, []), (288, -529, 524, []), (376, -529, 502, []), (429, -529, 484, []),
    ] as [(Double, Double, Double, [Double])])
    func growsLikeApplesDock(pointer: Double, left: Double, right: Double, middles: [Double]) {
        let layout = DockLayout(tile: 70, largest: 100), slots = Array(repeating: DockLayout.Slot.icon, count: 11) + [.separator, .icon]
        #expect(layout.length(of: slots) == 940 && layout.thickness == 90)
        let places = layout.places(slots, pointer: pointer, strength: 1)
        #expect(abs(places[0].start - layout.side - left) <= 1.5 && abs(places[12].end + layout.side - right) <= 1.5)
        for (place, middle) in zip(places, middles) { #expect(abs(place.middle - middle) <= 1.2) }
    }

    @Test func emptyDockIsFine() { #expect(layout.places([], pointer: 3, strength: 1).isEmpty) }
}

struct EntryTests {
    private func app(_ id: String) -> DockApp { DockApp(id: id, path: "/Applications/\(id).app") }

    @Test func finderIsGoneAndNothingShowsTwice() {
        let entries = DockEntry.arrange(kept: [app("cove"), app("music")], open: [app("com.apple.finder"), app("music"), app("terminal"), app("app.cove.Dock")], folders: ["/d"])
        #expect(entries == [.app(app("cove")), .app(app("music")), .app(app("terminal")), .separator(1), .folder("/d"), .trash])
    }

    @Test func noSeparatorWithoutNeed() {
        #expect(DockEntry.arrange(kept: [app("a")], open: [app("a")], folders: []) == [.app(app("a")), .separator(1), .trash])
        #expect(DockEntry.arrange(kept: [], open: [], folders: []) == [.trash])
    }

    @Test func recentAppsGetAPartOfTheirOwn() {
        let entries = DockEntry.arrange(kept: [app("a")], open: [app("b")], recent: [app("a"), app("c"), app("d"), app("e")], showsRecent: true, folders: [])
        #expect(entries == [.app(app("a")), .separator(0), .app(app("c")), .app(app("d")), .app(app("b")), .separator(1), .trash])
    }

    @Test func everythingStaysInItsPart() {
        let entries: [DockEntry] = [.app(app("a")), .app(app("b")), .separator(1), .folder("/x"), .trash]
        #expect(DockEntry.allowed(4, for: .app(app("c")), in: entries) == 2)
        #expect(DockEntry.allowed(0, for: .folder("/y"), in: entries) == 3)
        #expect(DockEntry.allowed(9, for: .folder("/y"), in: entries) == 4)
        #expect(DockEntry.allowed(1, for: .app(app("c")), in: entries) == 1)
        #expect(DockEntry.allowed(3, for: .app(app("c")), in: [.trash]) == 0)
    }

    @Test func movedAppsAreKept() {
        let before = [app("a"), app("away"), app("b")]
        let after = DockEntry.kept(after: .app(app("c")), in: [.app(app("b")), .app(app("c")), .app(app("a")), .app(app("open")), .trash], before: before)
        #expect(after == [app("b"), app("c"), app("a"), app("away")])
        #expect(DockEntry.kept(after: .folder("/x"), in: [], before: before) == before)
    }

    /// From a small laptop to a very wide screen, with few and many icons, and the pointer anywhere: nothing leaves the screen.
    @Test(arguments: [800.0, 1024, 1280, 1440, 1512, 1728, 1920, 2560, 3440, 5120, 6016]) func fitsOnEveryScreen(length: Double) {
        for count in [1, 5, 12, 25, 40] {
            let slots = [DockLayout.Slot](repeating: .icon, count: count) + [.separator, .icon, .icon]
            for (tile, largest) in [(16.0, 128.0), (48, 128), (70, 112), (128, 128)] {
                let layout = DockLayout(tile: tile, largest: largest).fitting(slots, in: length)
                #expect(layout.tile <= tile && layout.largest <= largest && layout.largest >= layout.tile)
                // More than fifty icons of the smallest size don't fit on 800 points in Apple's Dock either.
                guard layout.length(of: slots) <= length - 120 else { #expect(layout.tile == 16); continue }
                for pointer in stride(from: -length / 2, through: length / 2, by: length / 40) {
                    let places = layout.places(slots, pointer: pointer, strength: 1)
                    #expect(places[0].start - layout.side >= -length / 2 && places[places.count - 1].end + layout.side <= length / 2)
                    // Next to each other without gaps or overlaps, whatever the pointer does.
                    #expect(zip(places, places.dropFirst()).allSatisfy { abs($0.end - $1.start) < 0.001 && $0.length > 0 })
                }
            }
        }
    }

    @Test func aFolderStandsInTheDockOnlyOnce() {
        #expect(DockEntry.arrange(kept: [], open: [], folders: ["/a", "/b", "/a"]) == [.folder("/a"), .folder("/b"), .trash])
        // Drives come after the folders, and nothing can be put between or behind them.
        let entries = DockEntry.arrange(kept: [app("a")], open: [], folders: ["/a", "/b"], drives: ["/Volumes/Stick"])
        #expect(entries == [.app(app("a")), .separator(1), .folder("/a"), .folder("/b"), .drive("/Volumes/Stick"), .trash])
        #expect(!DockEntry.drive("/Volumes/Stick").isMovable && DockEntry.drive("/a") != .folder("/a"))
        #expect(DockEntry.allowed(9, for: .folder("/c"), in: entries) == 4)
        #expect(DockEntry.allowed(9, for: .app(app("c")), in: entries) == 1)
    }

    @Test func aLongDockGetsSmaller() {
        let slots = [DockLayout.Slot](repeating: .icon, count: 40), layout = DockLayout(tile: 70, largest: 112)
        let small = layout.fitting(slots, in: 1120)
        #expect(small.length(of: slots) <= 1000 && small.tile > 16 && small.largest > small.tile)
        #expect(layout.fitting([.icon], in: 1000) == layout)
    }

    @Test func readsApplesSettings() {
        let tile: [String: Any] = ["tile-data": ["bundle-identifier": "x.y", "file-data": ["_CFURLString": "file:///Applications/Mein%20Programm.app/"]]]
        let dock = AppleDock(["persistent-apps": [tile, ["tile-type": "spacer-tile"]], "tilesize": 70, "largesize": 16, "autohide": 1, "magnification": 0])
        #expect(dock.apps == [DockApp(id: "x.y", path: "/Applications/Mein Programm.app")])
        #expect(dock.tile == 70 && dock.largest == 112 && dock.isHiding && !dock.isGrowing)
        #expect(AppleDock([:]).tile == 48)
    }
}

/// Three screens side by side, of different sizes, and others above each other.
struct EdgeTests {
    private let beside = [CGRect(x: 0, y: 0, width: 2560, height: 1440), CGRect(x: 2560, y: -175, width: 1080, height: 1920), CGRect(x: -1920, y: 121, width: 1920, height: 1080)]

    @Test func theLowerEdgeIsFreeOnScreensBesideEachOther() {
        #expect(Edges.standing(beside, at: .bottom, onAll: true) == [0, 1, 2])
        #expect(Edges.standing(beside, at: .bottom, onAll: false) == [0])
    }

    @Test func neverBetweenTwoScreens() {
        #expect(Edges.standing(beside, at: .left, onAll: true) == [2])
        #expect(Edges.standing(beside, at: .right, onAll: true) == [1])
        // Apple's Dock also goes to the outermost screen.
        #expect(Edges.standing(beside, at: .left, onAll: false) == [2])
        #expect(Edges.standing(beside, at: .right, onAll: false) == [1])
        let above = [CGRect(x: 0, y: 0, width: 1920, height: 1080), CGRect(x: 200, y: -900, width: 1440, height: 900)]
        #expect(Edges.standing(above, at: .bottom, onAll: true) == [1])
        #expect(Edges.standing(above, at: .bottom, onAll: false) == [1])
        #expect(Edges.standing(above, at: .left, onAll: true) == [0, 1])
    }

    @Test func thereIsAlwaysOneButNeverOneWithoutAScreen() {
        #expect(Edges.standing([], at: .bottom, onAll: true).isEmpty)
        for side in DockSide.allCases { #expect(Edges.standing([CGRect(x: 0, y: 0, width: 800, height: 600)], at: side, onAll: false) == [0]) }
        // Mirrored screens lie on top of each other.
        let same = Array(repeating: CGRect(x: 0, y: 0, width: 800, height: 600), count: 2)
        for side in DockSide.allCases { #expect(!Edges.standing(same, at: side, onAll: true).isEmpty) }
    }
}

@Suite struct ShrunkWindows {
    private func window(_ id: Int, _ title: String) -> DockWindow { DockWindow(app: DockApp(id: "a", path: "/a.app"), id: id, title: title) }

    @Test func theyKeepTheirOrderAndShowTheirTitleOfNow() {
        let after = DockWindow.following([window(3, "c"), window(1, "a"), window(2, "b")], now: [window(1, "new"), window(4, "d"), window(3, "c")])
        #expect(after.map(\.id) == [3, 1, 4])
        #expect(after.map(\.title) == ["c", "new", "d"])
        #expect(DockWindow.following([], now: []).isEmpty)
    }
}
