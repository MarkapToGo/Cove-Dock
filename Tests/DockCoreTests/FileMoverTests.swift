import Foundation
import Testing
@testable import DockCore

struct FileMoverTests {
    @Test func neverReplacesAnything() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: "CoveDock-\(UUID().uuidString)")
        defer { try? files.removeItem(at: root) }
        let from = root.appending(path: "from"), to = root.appending(path: "to")
        for folder in [from, to] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
        func write(_ folder: URL, _ text: String) throws -> URL { let file = folder.appending(path: "a.txt"); try Data(text.utf8).write(to: file); return file }
        func read(_ url: URL) throws -> String { String(decoding: try Data(contentsOf: url), as: UTF8.self) }

        let new = try write(from, "new")
        _ = try write(to, "old")
        #expect(throws: FileMover.Problem.exists) { try FileMover.put(new, into: to, copy: false) }
        #expect(try read(to.appending(path: "a.txt")) == "old" && read(new) == "new")
        let copy = try FileMover.put(new, into: to, copy: true, newName: true)
        #expect(copy.lastPathComponent == "a 2.txt" && files.fileExists(atPath: new.path))
        let moved = try FileMover.put(new, into: to, copy: false, newName: true)
        #expect(moved.lastPathComponent == "a 3.txt" && !files.fileExists(atPath: new.path))
        #expect(try read(to.appending(path: "a.txt")) == "old")

        // A dot in the name of a folder is no ending.
        for folder in [from, to] { try files.createDirectory(at: folder.appending(path: "Version 1.2"), withIntermediateDirectories: true) }
        #expect(try FileMover.put(from.appending(path: "Version 1.2"), into: to, copy: false, newName: true).lastPathComponent == "Version 1.2 2")

        #expect(throws: FileMover.Problem.intoItself) { try FileMover.put(root, into: to, copy: false) }
        #expect(throws: FileMover.Problem.intoItself) { try FileMover.put(to, into: to, copy: true) }
        #expect(try FileMover.put(moved, into: to, copy: false) == moved, "already there")
        #expect(FileMover.moves(moved, to: from))
    }
}
