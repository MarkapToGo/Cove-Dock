import AppKit
import DockCore
import Testing
@testable import CoveDock

@MainActor @Suite(.serialized) struct DriveTests {
    @Test func volumesOnTheSameDiskBelongTogether() {
        let all = [Drives.Drive(path: "/Volumes/A", id: "a", device: "one"), .init(path: "/Volumes/B", id: "b", device: "one"), .init(path: "/Volumes/C", id: "c", device: "two"),
                   .init(path: "/Volumes/Server", id: "s", device: nil, isLocal: false), .init(path: "/Volumes/Server 2", id: "t", device: nil, isLocal: false)]
        #expect(Drives.others("/Volumes/A", in: all).map(\.id) == ["b"])
        #expect(Drives.others("/Volumes/C", in: all).isEmpty)
        #expect(Drives.others("/Volumes/Server", in: all).isEmpty, "two servers are not the same disk")
        #expect(Drives.others("/Volumes/Gone", in: all).isEmpty)
        #expect(Drives.once(["/Volumes/A", "/Volumes/B", "/Volumes/C", "/Volumes/Server", "/Volumes/Gone"], in: all) == ["/Volumes/A", "/Volumes/C", "/Volumes/Server", "/Volumes/Gone"], "each disk once")
    }

    /// Busy is something else than without windows.
    @Test func windowsOfABusyAppStay() {
        let busy = DockApp(id: "busy", path: "/busy.app"), other = DockApp(id: "other", path: "/other.app")
        func window(_ app: DockApp, _ id: Int) -> DockWindow { DockWindow(app: app, id: id, title: "\(id)") }
        let known = [window(busy, 1), window(other, 2), window(busy, 3)]
        #expect(DockWindow.following(known, now: Windows.keeping(known, of: [busy], beside: [window(other, 4)])).map(\.id) == [1, 3, 4])
        #expect(Windows.keeping(known, of: [], beside: [window(other, 2)]).map(\.id) == [2])
        #expect(Windows.keeping(known, of: [busy], beside: [window(busy, 1)]).map(\.id) == [1, 3], "none twice")
        #expect([0, 5, 20, 500].map(Windows.pause) == [1, 5, 20, 60], "asked less and less often, but never given up")
    }

    @Test func desktopsAlsoForAppsThatWereOpenBefore() throws {
        let app = try #require(NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier != nil }), id = try #require(app.bundleIdentifier), kept = UserDefaults.standard.object(forKey: "Desktops")
        defer { UserDefaults.standard.set(kept, forKey: "Desktops") }
        UserDefaults.standard.set([String: String](), forKey: "Desktops")
        #expect(Desktops.waiting(NSWorkspace.shared.runningApplications).isEmpty)
        UserDefaults.standard.set([id: "every"], forKey: "Desktops")
        #expect(Set(Desktops.waiting(NSWorkspace.shared.runningApplications).map(\.bundleIdentifier)) == [id])
    }

    @Test func aDriveHasAMenuAndTakesFiles() {
        let titles = TileMenu.make(.drive("/Volumes/Stick")).items.map(\.title)
        #expect(titles == [text("Open"), text("Eject"), "", text("Hide This Drive")])
        #expect(OpenApps.shared.picture(of: .drive("/"), size: 64) != nil)
    }

    @Test func clickingAgainPutsWindowsAwayAndBringsTheSameBack() {
        func answer(_ windows: [(Int, Bool)], _ isFront: Bool, _ before: [Int] = []) -> [[Int]] {
            let answer = Windows.answer(windows.map { (id: $0.0, isShrunk: $0.1) }, isFront: isFront, before: before)
            return [answer.goes, answer.comes]
        }
        #expect(answer([(1, false), (2, false)], true) == [[1, 2], []])
        #expect(answer([(1, false), (2, true)], true) == [[1], []], "2 was put away before and is left alone")
        #expect(answer([(1, true), (2, true)], true, [1]) == [[], [1]], "only the one from the last click comes back")
        #expect(answer([(1, true), (2, true)], false, [1]) == [[], [1]], "also if another app came to the front since then")
        #expect(answer([(1, false), (2, true)], false, [1, 2]) == [[], []], "an app behind others comes to the front as always")
        #expect(answer([(3, true)], true, [1]) == [[], []], "the user put this one away")
        #expect(answer([], true, [1]) == [[], []])
    }

    @Test func aWindowBelongsToTheScreenThatShowsMostOfIt() {
        let main = CGRect(x: 0, y: 0, width: 2560, height: 1440), right = CGRect(x: 2560, y: -200, width: 1080, height: 1920), left = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let all = [main, right, left]
        func screens(_ window: CGRect?) -> [Int] { all.indices.filter { Windows.stands(window, on: all[$0], of: all) } }
        #expect(screens(CGRect(x: 100, y: 100, width: 800, height: 600)) == [0])
        #expect(screens(CGRect(x: 2400, y: 100, width: 800, height: 600)) == [1], "most of it is on the right")
        #expect(screens(CGRect(x: -500, y: 100, width: 800, height: 600)) == [2])
        #expect(screens(CGRect(x: -400, y: 100, width: 800, height: 600)).count == 1, "exactly half and half is on one, not on both")
        #expect(screens(CGRect(x: 9000, y: 9000, width: 800, height: 600)) == [0, 1, 2], "never lost")
        #expect(screens(nil) == [0, 1, 2])
    }

    /// With a disk image made for this: DOCK_DRIVES is an empty folder for it.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["DOCK_DRIVES"] != nil)) func realDisksComeAndGo() async throws {
        let folder = try #require(ProcessInfo.processInfo.environment["DOCK_DRIVES"]), name = "CoveDockTest", path = "/Volumes/\(name)", image = "\(folder)/\(name).dmg"
        try #require(!FileManager.default.fileExists(atPath: path))
        @concurrent func run(_ words: [String]) async throws {
            let tool = Process()
            tool.executableURL = URL(filePath: "/usr/bin/hdiutil")
            tool.arguments = words
            tool.standardOutput = nil
            tool.standardError = nil
            try tool.run()
            tool.waitUntilExit()
            #expect(tool.terminationStatus == 0)
        }
        func until(_ isThere: Bool) async throws -> Bool {
            for _ in 0..<50 { if Drives.shared.paths.contains(path) == isThere { return true }; try await Task.sleep(for: .milliseconds(100)) }
            return false
        }
        let kept = (UserDefaults.standard.persistentDomain(forName: ProcessInfo.processInfo.processName)?[Choices.drivesKey], Choices.hiddenDrives)
        defer { UserDefaults.standard.set(kept.0, forKey: Choices.drivesKey); Choices.hiddenDrives = kept.1; try? FileManager.default.removeItem(atPath: image) }
        UserDefaults.standard.set(true, forKey: Choices.drivesKey)
        Drives.shared.start()
        try await run(["create", "-size", "20m", "-fs", "APFS", "-volname", name, image, "-quiet"])
        try await run(["attach", "-noautoopen", image, "-quiet"])
        #expect(try await until(true))
        #expect(OpenApps.shared.entries.contains(.drive(path)))
        Drives.shared.hide(path)
        #expect(!Drives.shared.paths.contains(path))
        Choices.hiddenDrives = []
        #expect(Drives.shared.paths.contains(path))
        // Something on it is open: nothing is torn away.
        let file = path + "/open.txt"
        FileManager.default.createFile(atPath: file, contents: Data("a".utf8))
        let handle = try #require(FileHandle(forWritingAtPath: file))
        #expect(await Drives.unmount(path, isWhole: true) != nil)
        #expect(FileManager.default.fileExists(atPath: file))
        try handle.close()
        #expect(await Drives.unmount(path, isWhole: true) == nil)
        #expect(try await until(false))
        #expect(!OpenApps.shared.entries.contains(.drive(path)))
    }
}
