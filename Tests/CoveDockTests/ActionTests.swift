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
    private static let keys = ["Tile", "Largest", "Grows", "Side", "Hides", "Jumps", "Dots", "Recent", "MinimizesIntoApp", "Kept", "Folders", "FolderViews", "FolderLooks", "FolderOrders", "RecentApps", "MenuIcon", "MenuIconStyle"]

    /// The choices are as before afterwards.
    private func withChoices(_ body: () async throws -> Void) async throws {
        try await ChoicesTurn.take()
        defer { ChoicesTurn.give() }
        let store = UserDefaults.standard, before = Self.keys.map { store.object(forKey: $0) }
        defer { for (key, value) in zip(Self.keys, before) { store.set(value, forKey: key) } }
        for key in Self.keys { store.removeObject(forKey: key) }
        try await body()
    }

    /// One color by default, others or none if wanted, and an own picture as large as the rest.
    @Test func theIconInTheMenuBarCanBeChanged() async throws {
        try await withChoices {
            Choices.prepare()
            let folder = FileManager.default.temporaryDirectory.appending(path: "cove-menu-\(UUID().uuidString)", directoryHint: .isDirectory), usual = MenuIcon.folder
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            MenuIcon.folder = folder
            let menu = StatusMenu()
            defer { MenuIcon.chosen = .none; menu.show(); MenuIcon.folder = usual; try? FileManager.default.removeItem(at: folder) }
            #expect(MenuIcon.chosen == .face)
            menu.show()
            #expect(menu.item?.button?.image?.isTemplate == true && menu.item?.button?.image?.size == NSSize(width: 18, height: 18))
            MenuIcon.chosen = .color
            menu.show()
            #expect(menu.item?.button?.image?.isTemplate == false && menu.item?.button?.image?.size == NSSize(width: 18, height: 18))
            MenuIcon.chosen = .none
            menu.show()
            #expect(menu.item == nil && MenuIcon.chosen == .none)
            // No picture yet: the usual one.
            MenuIcon.chosen = .own
            #expect(MenuIcon.chosen == .face)
            let red = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }
            let file = folder.appending(path: "red.tiff")
            try #require(red.tiffRepresentation).write(to: file)
            try MenuIcon.take(file)
            menu.show()
            #expect(MenuIcon.chosen == .own)
            let image = try #require(menu.item?.button?.image), map = try #require(IconShape.draw(18) { image.draw(in: $0) })
            #expect((map.colorAt(x: 9, y: 9)?.redComponent ?? 0) > 0.8 && (map.colorAt(x: 2, y: 9)?.alphaComponent ?? 0) > 0.8, "fills the place")
            #expect(throws: (any Error).self) { try MenuIcon.take(folder.appending(path: "missing.png")) }
            #expect(Set(MenuIcon.allCases.map(\.title)).count == 5)
        }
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

    /// A picture of one color, or with a see-through edge.
    private func picture(_ name: String, _ color: NSColor, width: Int = 300, height: Int = 200, edge: CGFloat = 0, in folder: URL) throws -> URL {
        let map = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: map)
        color.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).insetBy(dx: edge, dy: edge).fill()
        NSGraphicsContext.restoreGraphicsState()
        let file = folder.appending(path: name)
        try #require(map.representation(using: .png, properties: [:])).write(to: file)
        return file
    }

    @Test func anAppCanHaveAnotherIcon() async throws {
        let work = FileManager.default.temporaryDirectory.appending(path: "cove-icons-\(UUID().uuidString)"), before = OwnIcons.shared.folder
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { OwnIcons.shared.folder = before; UserDefaults.standard.removeObject(forKey: Choices.ownIconsKey); try? FileManager.default.removeItem(at: work) }
        try await withChoices {
            OwnIcons.shared.folder = work.appending(path: "Icons")
            let app = DockApp(id: "com.apple.calculator", path: "/System/Applications/Calculator.app"), clock = DockApp(id: "com.apple.clock", path: "/System/Applications/Clock.app")
            let red = try picture("red.png", .red, in: work)
            @MainActor func menu() -> [String] { self.all(TileMenu.make(.app(app))).map(\.0) }
            @MainActor func look(_ app: DockApp) -> Data? { OpenApps.shared.icon(of: .app(app))?.tiffRepresentation }
            let change = text("Options") + "/" + text("Change Icon …"), original = text("Options") + "/" + text("Original Icon")
            // A trial function, so nothing of it is there until it is switched on.
            #expect(!menu().contains(change))
            UserDefaults.standard.set(true, forKey: Choices.ownIconsKey)
            #expect(menu().contains(change) && !menu().contains(original))

            let plain = look(app), other = look(clock)
            let drawn = OpenApps.shared.picture(of: .app(app), size: 64)
            try OwnIcons.shared.set(red, for: app)
            #expect(look(app) != plain && look(clock) == other && menu().contains(original))
            #expect(OpenApps.shared.picture(of: .app(app), size: 64) !== drawn)
            #expect(FileManager.default.fileExists(atPath: red.path))
            // It is there again after a restart, also without the picture it came from.
            let red2 = look(app)
            try FileManager.default.removeItem(at: red)
            OwnIcons.shared.folder = work.appending(path: "Icons")
            #expect(look(app) == red2)

            UserDefaults.standard.set(false, forKey: Choices.ownIconsKey)
            #expect(look(app) == plain)
            UserDefaults.standard.set(true, forKey: Choices.ownIconsKey)
            #expect(look(app) == red2)
            // No picture: nothing changes.
            let broken = work.appending(path: "broken.png")
            try Data("no picture".utf8).write(to: broken)
            #expect(throws: (any Error).self) { try OwnIcons.shared.set(broken, for: app) }
            #expect(look(app) == red2)
            try choose(original, in: .app(app))
            #expect(look(app) == plain && !menu().contains(original))
            // The icon of another app.
            try OwnIcons.shared.set(URL(filePath: "/System/Applications/Clock.app"), for: app)
            #expect(look(app) != plain)
        }
    }

    /// Many apps with several icons to choose from put the chosen one on their own file.
    @Test func noticesAnAppThatChangesItsOwnFile() throws {
        let work = FileManager.default.temporaryDirectory.appending(path: "cove-icons-\(UUID().uuidString)"), file = work.appending(path: "Thing.app")
        try FileManager.default.createDirectory(at: file.appending(path: "Contents"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        let entry = DockEntry.app(DockApp(id: "test.thing", path: file.path)), before = OpenApps.shared.picture(of: entry, size: 64)
        #expect(OpenApps.shared.picture(of: entry, size: 64) === before)
        let red = try #require(NSImage(contentsOf: picture("red.png", .red, width: 256, height: 256, in: work)))
        #expect(NSWorkspace.shared.setIcon(red, forFile: file.path))
        #expect(OpenApps.shared.picture(of: entry, size: 64) !== before)
    }

    @Test func anotherIconGetsTheSizeOfTheOthers() throws {
        let work = FileManager.default.temporaryDirectory.appending(path: "cove-icons-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        func made(_ file: URL) throws -> (Int, Int) -> CGFloat {
            let map = try #require(OwnIcons.picture(from: file).flatMap(NSBitmapImageRep.init))
            #expect(map.pixelsWide == 512 && map.pixelsHigh == 512)
            return { map.colorAt(x: $0, y: $1)?.alphaComponent ?? -1 }
        }
        // A photo fills the shape of Apple's icons, with round corners.
        let photo = try made(picture("a.png", .red, in: work))
        #expect(photo(256, 256) > 0.99 && photo(256, 56) > 0.99 && photo(56, 256) > 0.99 && photo(30, 256) == 0 && photo(54, 54) == 0)
        // With space around it, it is taken as it is.
        let icon = try made(picture("b.png", .red, width: 200, height: 200, edge: 20, in: work))
        #expect(icon(256, 256) > 0.99 && icon(60, 60) > 0.99 && icon(40, 256) == 0)
    }

    @Test func everyIconCanHaveTheShapeOfApples() async throws {
        func icon(_ body: @escaping (NSRect) -> Void) -> NSImage { NSImage(size: NSSize(width: 512, height: 512), flipped: false) { NSColor.red.setFill(); body($0); return true } }
        let square = icon { $0.fill() }, inner = icon { $0.insetBy(dx: 90, dy: 90).fill() }, circle = icon { NSBezierPath(ovalIn: $0).fill() }
        let wide = icon { $0.insetBy(dx: 0, dy: 120).fill() }, large = icon { NSBezierPath(roundedRect: $0, xRadius: 115, yRadius: 115).fill() }, nothing = icon { _ in }
        #expect(IconShape.look(at: square)?.kind == .square && IconShape.look(at: inner)?.kind == .square)
        #expect(IconShape.look(at: circle)?.kind == .free && IconShape.look(at: wide)?.kind == .free)
        #expect(IconShape.look(at: large)?.kind == .rounded && IconShape.look(at: nothing) == nil)
        let apple = NSWorkspace.shared.icon(forFile: "/System/Applications/Calculator.app")
        #expect(IconShape.look(at: apple)?.kind == .fits && IconShape.fit(apple, isDark: false) === apple && IconShape.fit(nothing, isDark: false) === nothing)
        for other in [square, inner, circle, wide, large] {
            for isDark in [false, true] {
                let new = IconShape.fit(other, isDark: isDark)
                #expect(IconShape.look(at: new)?.kind == .fits)
                #expect(IconShape.fit(new, isDark: isDark) === new, "never twice")
            }
        }
        try await withChoices {
            defer { UserDefaults.standard.removeObject(forKey: Choices.roundKey) }
            let app = DockEntry.app(DockApp(id: "com.apple.calculator", path: "/System/Applications/Calculator.app")), before = OpenApps.shared.icon(of: app)?.tiffRepresentation
            UserDefaults.standard.set(true, forKey: Choices.roundKey)
            #expect(OpenApps.shared.icon(of: app)?.tiffRepresentation == before)
            #expect(OpenApps.shared.icon(of: app) === OpenApps.shared.icon(of: app))
        }
    }

    /// Every modpack runs as the same Java.
    @Test func eachGameKeepsItsOwnChoice() async throws {
        let work = FileManager.default.temporaryDirectory.appending(path: "cove-icons-\(UUID().uuidString)"), before = OwnIcons.shared.folder
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { OwnIcons.shared.folder = before; UserDefaults.standard.removeObject(forKey: Choices.ownIconsKey); try? FileManager.default.removeItem(at: work) }
        try await withChoices {
            OwnIcons.shared.folder = work.appending(path: "Icons")
            UserDefaults.standard.set(true, forKey: Choices.ownIconsKey)
            func start(_ folder: String) throws -> Process {
                let program = Process()
                (program.executableURL, program.arguments, program.currentDirectoryURL) = (URL(filePath: "/bin/sleep"), ["20"], URL(filePath: folder))
                try program.run()
                return program
            }
            let games = [try start("/usr/lib"), try start("/usr/bin"), try start("/usr/lib")]
            defer { for game in games { game.terminate() } }
            let apps = games.map { DockApp(process: $0.processIdentifier, path: "/bin/sleep") }
            try OwnIcons.shared.set(picture("c.png", .red, in: work), for: apps[0])
            // The third one is the first game, started again.
            #expect(apps.map { OwnIcons.shared.version(of: $0) != nil } == [true, false, true])
        }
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
