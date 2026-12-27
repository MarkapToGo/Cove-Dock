import AppKit
import Testing
@testable import CoveDock

struct GameIconTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "cove-game-\(UUID().uuidString)")
    private func write(_ path: String, _ text: String) throws {
        let file = root.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }
    private func picture(_ folder: String, _ words: [String] = []) -> String? {
        GameIcons.picture(.init(folder: root.path(percentEncoded: false) + folder, words: words)).map { String(decoding: $0, as: UTF8.self) }
    }
    private func list(_ name: String, _ sum: Character) -> String { "{\"objects\":{\"\(name)\":{\"hash\":\"\(String(repeating: sum, count: 40))\",\"size\":1}}}" }

    @Test func theModpackComesBeforeMinecraftAndTheLauncher() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let a = String(repeating: "a", count: 40), pack = "Instances/My Pack", assets = root.path(percentEncoded: false) + "/Install/assets"
        try write("Install/assets/indexes/30.json", list("icons/minecraft.icns", "a"))
        try write("Install/assets/objects/aa/\(a)", "minecraft")
        try write("\(pack)/icon.png", "launcher")
        let words = ["java", "-Xdock:icon=icon.png", "Main", "--accessToken", "secret", "--assetsDir", assets, "--assetIndex", "30"]
        #expect(picture("/" + pack, words) == "minecraft")
        // Without a word about the files, as with launchers that hand them over in another way.
        #expect(picture("/" + pack) == "minecraft")

        try write("\(pack)/icons/pack.icns", "pack")
        func options(_ isOn: Bool, _ path: String) throws { try write("\(pack)/config/fancymenu/options.txt", "B:show_custom_window_icon = '\(isOn)';\r\nS:custom_window_icon_macos = '\(path)';\r\nS:custom_window_icon_32 = 'x';") }
        try options(true, "/icons/pack.icns")
        #expect(picture("/" + pack, words) == "pack")
        #expect(picture("", ["java", "--gameDir", pack]) == "pack")
        try options(true, "[source:local]/icons/pack.icns")
        #expect(picture("/" + pack, words) == "pack")
        for (isOn, path) in [(false, "/icons/pack.icns"), (true, ""), (true, "/icons/missing.icns"), (true, "/../../Install/assets/indexes/30.json")] {
            try options(isOn, path)
            #expect(picture("/" + pack, words) == "minecraft")
        }
    }

    @Test func otherLaunchersAndPrograms() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        for (place, sum) in [("meta/assets", "b"), ("old/assets", "c")] {
            let full = String(repeating: sum, count: 40)
            try write("\(place)/indexes/1.json", list(sum == "b" ? "icons/minecraft.icns" : "minecraft/icons/minecraft.icns", Character(sum)))
            try write("\(place)/objects/\(sum)\(sum)/\(full)", place)
        }
        try write("profiles/x/options.txt", ""); try write("old/instances/y/minecraft/options.txt", ""); try write("plain/icon.png", "own")
        #expect(picture("/profiles/x") == "meta/assets")
        #expect(picture("/old/instances/y/minecraft") == "old/assets")
        // Any Java program can be started with an icon.
        #expect(GameIcons.Start(folder: "/f", words: ["java", "-Xdock:icon=/i.png"]).icon == "/i.png")
        #expect(GameIcons.picture(.init(folder: "/usr/bin", words: ["java"])) == nil)
        #expect(GameIcons.picture(.init(folder: "/usr/bin", words: ["java", "--gameDir"])) == nil)
    }

    @Test func readsHowAProgramWasStarted() throws {
        let program = Process()
        program.executableURL = URL(filePath: "/bin/sleep")
        program.arguments = ["20"]
        program.currentDirectoryURL = URL(filePath: "/usr/lib")
        try program.run()
        defer { program.terminate() }
        #expect(GameIcons.words(of: program.processIdentifier) == ["/bin/sleep", "20"])
        #expect(GameIcons.start(of: program.processIdentifier)?.folder == "/usr/lib")
        #expect(GameIcons.words(of: -5).isEmpty && GameIcons.start(of: -5) == nil)
    }
}
