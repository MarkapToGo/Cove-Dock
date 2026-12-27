import CryptoKit
import Foundation
import Testing
@testable import DockCore

/// A folder of its own for each test, gone afterwards.
private final class Workbench {
    let root = FileManager.default.temporaryDirectory.appending(path: "cove-update-\(UUID().uuidString)", directoryHint: .isDirectory)
    init() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: root) }
    func folder(_ path: String) throws -> URL {
        let folder = root.appending(path: path, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
    func file(_ path: String, _ text: String) throws { try Data(text.utf8).write(to: root.appending(path: path)) }
    func text(_ path: String) -> String? { try? String(contentsOf: root.appending(path: path), encoding: .utf8) }
}

struct UpdatesTests {
    private let key = Curve25519.Signing.PrivateKey()

    /// A release in a folder, as it lies on GitHub: an app with only the most necessary parts.
    private func release(_ version: String, in folder: URL, identifier: String = Updates.identifier, says: String = Updates.identifier) throws -> Updates {
        let app = folder.appending(path: "neu/Cove Dock.app"), files = FileManager.default
        try files.createDirectory(at: app.appending(path: "Contents/MacOS"), withIntermediateDirectories: true)
        try files.copyItem(at: URL(filePath: "/usr/bin/true"), to: app.appending(path: "Contents/MacOS/CoveDock"))
        let info = ["CFBundleIdentifier": identifier, "CFBundleExecutable": "CoveDock", "CFBundleShortVersionString": version, "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: app.appending(path: "Contents/Info.plist"))
        func run(_ tool: String, _ arguments: [String]) throws {
            let process = Process()
            process.executableURL = URL(filePath: tool)
            process.arguments = arguments
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            try #require(process.terminationStatus == 0)
        }
        try run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
        let archive = folder.appending(path: "Cove-Dock.zip")
        try? files.removeItem(at: archive)
        try run("/usr/bin/ditto", ["-c", "-k", "--keepParent", app.path, archive.path])
        try files.removeItem(at: folder.appending(path: "neu"))
        let data = try Data(contentsOf: archive)
        let text = try JSONEncoder().encode(Updates.Release(app: says, version: version, sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(), size: Int64(data.count)))
        try text.write(to: folder.appending(path: "update.json"))
        try Data(key.signature(for: text).base64EncodedString().utf8).write(to: folder.appending(path: "update.json.sig"))
        return Updates(source: folder, publicKey: key.publicKey.rawRepresentation.base64EncodedString())
    }

    @Test func findsChecksAndInstallsAnUpdate() async throws {
        let bench = try Workbench(), updates = try release("0.10.0", in: bench.root)
        #expect(try await updates.newest(after: "0.10.0") == nil)
        #expect(try await updates.newest(after: "0.11.0") == nil, "never an older one")
        let found = try #require(try await updates.newest(after: "0.9.3"))
        let app = try bench.folder("Programme/Cove Dock.app/Contents")
        try bench.file("Programme/Cove Dock.app/Contents/alt.txt", "alt")
        let new = try await updates.prepare(found, for: app.deletingLastPathComponent())
        #expect(bench.text("Programme/Cove Dock.app/Contents/alt.txt") == "alt", "nothing changes before Cove quits")
        try Updates.exchange(app.deletingLastPathComponent(), with: new)
        #expect(NSDictionary(contentsOf: app.appending(path: "Info.plist"))?["CFBundleShortVersionString"] as? String == "0.10.0")
        #expect(try String(contentsOf: new.appending(path: "Contents/alt.txt"), encoding: .utf8) == "alt")
    }

    @Test func refusesWhatIsNotGenuine() async throws {
        let bench = try Workbench(), updates = try release("2.0.0", in: bench.root), app = try bench.folder("Cove Dock.app")
        let good = try #require(try await updates.newest(after: "1.0.0"))
        // Someone else's key.
        let stranger = Updates(source: bench.root, publicKey: Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString())
        await #expect(throws: Updates.Problem.notSigned) { try await stranger.newest(after: "1.0.0") }
        // A changed download.
        let archive = bench.root.appending(path: "Cove-Dock.zip")
        var data = try Data(contentsOf: archive)
        data[data.count / 2] ^= 1
        try data.write(to: archive)
        await #expect(throws: Updates.Problem.damaged) { try await updates.prepare(good, for: app) }
        // A changed description.
        let text = bench.root.appending(path: "update.json")
        try Data(String(contentsOf: text, encoding: .utf8).replacingOccurrences(of: "2.0.0", with: "9.0.0").utf8).write(to: text)
        await #expect(throws: Updates.Problem.notSigned) { try await updates.newest(after: "1.0.0") }
        // Genuine, but another app.
        let other = try release("3.0.0", in: bench.root, identifier: "com.example.other")
        let release = try #require(try await other.newest(after: "1.0.0"))
        await #expect(throws: Updates.Problem.wrongApp) { try await other.prepare(release, for: app) }
        // Genuine, but an update of Cove, which has the same key.
        let cove = try self.release("4.0.0", in: bench.root, says: "app.cove.Cove")
        await #expect(throws: Updates.Problem.wrongApp) { try await cove.newest(after: "1.0.0") }
        #expect(Data(base64Encoded: Updates.standard.publicKey)?.count == 32)
    }
}
