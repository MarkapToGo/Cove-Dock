import AppKit
import Testing
@testable import CoveDock
@testable import DockCore

/// Tests that wait in between while the choices are changed take turns. There is only one set of them.
@MainActor enum ChoicesTurn {
    private static var isTaken = false
    static func take() async throws {
        while isTaken { try await Task.sleep(for: .milliseconds(10)) }
        isTaken = true
    }
    static func give() { isTaken = false }
}

/// What happens when something is chosen in a menu or let go over the Dock. Only throwaway files and the choices of the test itself.
@MainActor @Suite(.serialized) struct ActionTests {
    private static let keys = ["Tile", "Largest", "Grows", "Side", "Hides", "Jumps", "Dots", "Recent", "MinimizesIntoApp", "Kept", "Folders", "FolderViews", "FolderLooks", "FolderOrders", "RecentApps"]

    /// The choices are as before afterwards.
    private func withChoices(_ body: () async throws -> Void) async throws {
        try await ChoicesTurn.take()
        defer { ChoicesTurn.give() }
        let store = UserDefaults.standard, before = Self.keys.map { store.object(forKey: $0) }
        defer { for (key, value) in zip(Self.keys, before) { store.set(value, forKey: key) } }
        for key in Self.keys { store.removeObject(forKey: key) }
        try await body()
    }

    /// Every entry with its submenus, as "Options/Keep in Dock".
    private func all(_ menu: NSMenu, _ start: String = "") -> [(String, NSMenuItem)] {
        menu.items.filter { !$0.isSeparatorItem }.flatMap { item in [(start + item.title, item)] + (item.submenu.map { all($0, start + item.title + "/") } ?? []) }
    }

    private func choose(_ name: String, in entry: DockEntry) throws {
        let items = all(TileMenu.make(entry)), item = try #require(items.first { $0.0 == name }?.1, "\(name) is not in \(items.map(\.0))")
        #expect(item.isEnabled)
        _ = (item.target as? NSObject)?.perform(try #require(item.action))
    }

    @Test func theMenuOfAnAppKeepsItOrNot() async throws {
        try await withChoices {
            let app = DockApp(id: "test.not.running", path: "/System/Applications/Chess.app"), keep = text("Options") + "/" + text("Keep in Dock")
            Choices.kept = []
            #expect(all(TileMenu.make(.app(app))).map(\.0).last == text("Open"))
            #expect(!all(TileMenu.make(.app(app))).contains { $0.0 == text("Quit") }, "it doesn't run")
            try choose(keep, in: .app(app))
            #expect(Choices.kept == [app])
            #expect(all(TileMenu.make(.app(app))).first { $0.0 == keep }?.1.state == .on)
            try choose(keep, in: .app(app))
            #expect(Choices.kept.isEmpty)
        }
    }

    /// Two Java programs, one started twice, an app and its second copy, and Finder.
    @Test func everyProgramHasItsOwnIcon() {
        let java = "/Library/Java/jdk/Contents/Home/bin/java"
        let all = OpenApps.identify([("com.apple.finder", "/F/Finder.app/", 1), (nil, "/tmp/bare", 2), ("net.java.openjdk.java", java, 3), ("net.java.openjdk.java", java, 4), ("a", "/A.app/", 5), ("a", "/A.app/", 6), ("b", "/B.app", 7)])
        #expect(all.map(\.1) == [1, 2, 3, 4, 5, 6, 7])
        #expect(all.map(\.0.id) == ["com.apple.finder", "process.2", "process.3", "process.4", "a", "process.6", "b"])
        #expect(all.map(\.0.process) == [nil, 2, 3, 4, nil, 6, nil] && all[4].0.path == "/A.app")
        let entries = DockEntry.arrange(kept: [all[4].0], open: all.map(\.0), folders: [])
        #expect(entries.compactMap(\.app?.id) == ["a", "process.2", "process.3", "process.4", "process.6", "b"])
        #expect(entries.filter(\.isMovable).compactMap(\.app?.id) == ["a", "b"])
        // It can't be kept, because it couldn't be started again.
        let names = self.all(TileMenu.make(.app(all[1].0))).map(\.0)
        #expect(!names.contains(text("Options") + "/" + text("Keep in Dock")) && names.contains(text("Options") + "/" + text("Show in Cove")))
    }

    @Test func onlyJavaWithoutAnIconGetsTheCup() throws {
        let plain = NSWorkspace.shared.icon(for: .unixExecutable), own = NSWorkspace.shared.icon(for: .folder)
        #expect(JavaIcon.isWanted(for: "/jdk/Contents/Home/bin/java", icon: plain))
        #expect(!JavaIcon.isWanted(for: "/jdk/Contents/Home/bin/java", icon: own))
        #expect(!JavaIcon.isWanted(for: "/usr/bin/true", icon: plain))
        for isDark in [false, true] { #expect(JavaIcon.draw(isDark: isDark).tiffRepresentation != nil) }
    }

    /// The smallest choice under the pointer still makes a difference.
    @Test func magnificationIsNeverInvisible() async throws {
        try await withChoices {
            for tile in [Choices.sizes.lowerBound, 48, 72.6, Choices.sizes.upperBound] {
                UserDefaults.standard.set(tile, forKey: Choices.tileKey)
                UserDefaults.standard.set(Choices.sizes.lowerBound, forKey: Choices.largestKey)
                let grown = Choices.grownSizes(tile)
                #expect(grown.lowerBound < grown.upperBound)
                #expect(Choices.layout.largest >= min(tile * 1.25, Choices.sizes.upperBound - 1))
            }
        }
    }

    @Test func theMenuOfAFolderChangesOnlyThisFolder() async throws {
        try await withChoices {
            Choices.folders = ["/usr", "/tmp"]
            for (title, view) in [(text("Fan"), Choices.FolderView.fan), (text("Grid"), .grid), (text("List"), .list), (text("Automatic"), .automatic)] {
                try choose(title, in: .folder("/usr"))
                #expect(Choices.view(of: "/usr") == view && Choices.view(of: "/tmp") == .automatic)
            }
            for (title, order) in [(text("Name"), Choices.FolderOrder.name), (text("Kind"), .kind), (text("Date Created"), .created), (text("Date Modified"), .modified), (text("Date Added"), .added)] {
                try choose(title, in: .folder("/usr"))
                #expect(Choices.order(of: "/usr") == order && Choices.order(of: "/tmp") == .added)
            }
            try choose(text("Options") + "/" + text("Remove from Dock"), in: .folder("/usr"))
            #expect(Choices.folders == ["/tmp"])
            // A single file has no view and no order, and one that is gone can still be removed.
            for path in ["/etc/hosts", "/not/there"] {
                let names = all(TileMenu.make(.folder(path))).map(\.0)
                #expect(!names.contains(text("Fan")) && !names.contains(text("Name")) && names.contains(text("Options") + "/" + text("Remove from Dock")))
            }
        }
    }

    @Test func theMenuOfTheLineChangesTheDock() async throws {
        try await withChoices {
            let line = DockEntry.separator(1)
            try choose(text("Turn Hiding On"), in: line)
            #expect(Choices.isOn(Choices.hidesKey))
            try choose(text("Turn Hiding Off"), in: line)
            #expect(!Choices.isOn(Choices.hidesKey))
            try choose(text("Turn Magnification On"), in: line)
            #expect(Choices.isOn(Choices.growsKey))
            for (title, side) in [(text("Left"), DockSide.left), (text("Right"), .right), (text("Bottom"), .bottom)] {
                try choose(text("Position on Screen") + "/" + title, in: line)
                #expect(Choices.side == side)
                #expect(all(TileMenu.make(line)).filter { $0.0.hasPrefix(text("Position on Screen") + "/") && $0.1.state == .on }.map(\.0) == [text("Position on Screen") + "/" + title])
            }
        }
    }

    /// Each time a screen comes or goes the Docks are made anew. Nothing of the old ones may stay in memory.
    @Test(arguments: 0..<4) func aClosedDockIsGone(state: Int) async throws {
        let isSlow = ProcessInfo.processInfo.environment["CI"] != nil
        try await withChoices {
            UserDefaults.standard.set(state != 0, forKey: Choices.hidesKey)
            let screen = try #require(NSScreen.screens.first)
            weak var view: DockView?
            @MainActor func use() async throws {
                let dock = DockController(screen: screen)
                view = dock.view
                dock.peek(.milliseconds(50))
                // Closed while it is still coming out, at rest, with the keyboard, and with the pointer on it.
                if state > 0 { try await Task.sleep(for: .milliseconds(isSlow ? 1000 : 300)) }
                if state == 2 { dock.takeKeys() }
                if state == 3 { dock.pointerMoved(to: NSPoint(x: screen.frame.midX, y: screen.frame.minY + 1), hides: true, grows: true) }
                dock.close()
            }
            try await use()
            for _ in 0..<100 where view != nil { try await Task.sleep(for: .milliseconds(30)) }
            #expect(view == nil)
        }
    }

    /// An app asks while the pointer rests on the Dock: it stays. If it only came out under a resting pointer, it goes again.
    @Test func theDockStaysUnderThePointer() async throws {
        let isSlow = ProcessInfo.processInfo.environment["CI"] != nil
        try await withChoices {
            UserDefaults.standard.set(true, forKey: Choices.hidesKey)
            let screen = try #require(NSScreen.screens.first), dock = DockController(screen: screen)
            defer { dock.close() }
            func wait() async throws { try await Task.sleep(for: .milliseconds(isSlow ? 1500 : 400)) }
            let edge = NSPoint(x: screen.frame.midX, y: screen.frame.minY + 1), elsewhere = NSPoint(x: screen.frame.midX, y: screen.frame.midY)
            dock.pointerMoved(to: edge, hides: true, grows: true)
            #expect(dock.view.isShown)
            dock.peek(.milliseconds(50))
            try await wait()
            #expect(dock.view.isShown && dock.view.pointer != nil)
            dock.pointerMoved(to: elsewhere, hides: true, grows: true)
            #expect(!dock.view.isShown)
            dock.peek(.milliseconds(50))
            #expect(dock.view.isShown)
            // Other tests keep the Mac busy, so it can take a moment.
            for _ in 0..<100 where dock.view.isShown { try await Task.sleep(for: .milliseconds(50)) }
            #expect(!dock.view.isShown)
        }
    }

    @Test func itStartsOutLikeApplesDock() async throws {
        try await withChoices {
            #expect(Choices.prepare(), "the very first start")
            let apple = Choices.apple
            #expect(Choices.kept == apple.apps && Choices.side == apple.side && Choices.isOn(Choices.growsKey) == apple.isGrowing)
            #expect(Choices.tile == min(max(apple.tile, 16), 128) && !Choices.folders.isEmpty)
            // The second start changes nothing the user has done since.
            Choices.kept = [DockApp(id: "a", path: "/a.app")]
            #expect(!Choices.prepare())
            #expect(Choices.kept.map(\.id) == ["a"])
        }
    }

    @Test func movedAndRemovedThingsStayThatWay() async throws {
        try await withChoices {
            let one = DockApp(id: "one", path: "/1.app"), two = DockApp(id: "two", path: "/2.app")
            Choices.kept = [one, two]
            Choices.folders = ["/usr", "/tmp"]
            Choices.recent = [one, two]
            DockActions.changed(.app(two), [.app(two), .app(one), .separator(1), .folder("/usr"), .folder("/tmp"), .trash], false)
            #expect(Choices.kept == [two, one] && Choices.folders == ["/usr", "/tmp"])
            DockActions.changed(.folder("/tmp"), [.app(two), .app(one), .separator(1), .folder("/tmp"), .folder("/usr"), .trash], false)
            #expect(Choices.folders == ["/tmp", "/usr"])
            DockActions.changed(.app(two), [.app(one), .separator(1), .folder("/tmp"), .folder("/usr"), .trash], true)
            #expect(Choices.kept == [one] && Choices.recent == [one])
            DockActions.changed(.folder("/tmp"), [.app(one), .separator(1), .folder("/usr"), .trash], true)
            #expect(Choices.folders == ["/usr"])
            DockActions.changed(.trash, [], false)
            #expect(Choices.folders == ["/usr"] && Choices.kept == [one])
        }
    }

    @Test func filesLetGoOnAFolderAreMovedOrCopied() async throws {
        let files = FileManager.default, home = files.temporaryDirectory.appending(path: "CoveDockTest-\(UUID().uuidString)"), goal = home.appending(path: "Goal")
        try files.createDirectory(at: goal, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: home) }
        let moved = home.appending(path: "ünï “moved”.txt"), copied = home.appending(path: "copied.txt")
        for file in [moved, copied] { try Data(file.lastPathComponent.utf8).write(to: file) }
        func arrives(_ file: URL) async throws -> Bool {
            for _ in 0..<50 { if files.fileExists(atPath: goal.appending(path: file.lastPathComponent).path) { return true }; try await Task.sleep(for: .milliseconds(50)) }
            return false
        }
        DockActions.dropped([moved], .folder(goal.path), .move)
        DockActions.dropped([copied], .folder(goal.path), .copy)
        #expect(try await arrives(moved))
        #expect(try await arrives(copied))
        #expect(!files.fileExists(atPath: moved.path) && files.fileExists(atPath: copied.path))
        // Nowhere to go: nothing happens to the file.
        DockActions.dropped([copied], .separator(1), .move)
        #expect(files.fileExists(atPath: copied.path))
    }

}
