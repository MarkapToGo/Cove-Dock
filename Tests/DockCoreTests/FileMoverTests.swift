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
        // One from another disk among them: then all are copied, because that takes nothing away.
        #expect(FileMover.moves([moved, from], to: to) && !FileMover.moves([moved, URL(filePath: "/dev/null")], to: to) && !FileMover.moves([], to: to))
        // The disk behind a link counts. "/dev" is always one of its own.
        let link = root.appending(path: "link")
        try files.createSymbolicLink(at: link, withDestinationURL: URL(filePath: "/dev"))
        #expect(!FileMover.moves(moved, to: link) && FileMover.moves(URL(filePath: "/dev/null"), to: link))
    }

    /// Half a folder must not look like the whole one.
    @Test func leavesNothingHalfCopied() throws {
        let files = FileManager.default, root = files.temporaryDirectory.appending(path: "CoveDockHalf-\(UUID().uuidString)")
        let from = root.appending(path: "Fotos"), to = root.appending(path: "Ziel"), closed = from.appending(path: "zu.txt")
        for folder in [from, to] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
        defer { try? files.removeItem(at: root) }
        for name in ["a.txt", "zu.txt"] { try Data("x".utf8).write(to: from.appending(path: name)) }
        try files.setAttributes([.posixPermissions: 0], ofItemAtPath: closed.path)
        #expect(throws: (any Error).self) { try FileMover.put(from, into: to, copy: true) }
        #expect(try files.contentsOfDirectory(atPath: to.path).isEmpty && files.contentsOfDirectory(atPath: from.path).count == 2)
        try files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: closed.path)
        try FileMover.put(from, into: to, copy: true)
        #expect(try files.contentsOfDirectory(atPath: to.path) == ["Fotos"] && files.contentsOfDirectory(atPath: to.appending(path: "Fotos").path).count == 2)
    }

    /// Hundreds of files and folders with nearly the same names, moved and copied into two folders. Nothing is ever lost or replaced.
    @Test func nothingIsEverLost() throws {
        let files = FileManager.default, home = files.temporaryDirectory.appending(path: "CoveDockTest-\(UUID().uuidString)"), goals = ["A", "B"].map { home.appending(path: $0, directoryHint: .isDirectory) }
        for goal in goals { try files.createDirectory(at: goal, withIntermediateDirectories: true) }
        defer { try? files.removeItem(at: home) }
        let names = ["a.txt", "a 2.txt", "A.TXT", "a", "a.b.c", ".hidden", "ü.txt", "u\u{308}.txt", "Version 1.2", "x.tar.gz", "name.", "🙂 2", " "]
        func contents() throws -> [String] {
            try (files.enumerator(at: home, includingPropertiesForKeys: [.isRegularFileKey])?.compactMap { $0 as? URL } ?? []).filter { try $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true }.map { try String(contentsOf: $0, encoding: .utf8) }.sorted()
        }
        var expected: [String] = []
        for number in 0..<300 {
            let start = home.appending(path: "from \(number)", directoryHint: .isDirectory), name = names[number * 7 % names.count], isFolder = number % 3 == 0, isCopy = number % 4 == 0
            try files.createDirectory(at: start, withIntermediateDirectories: true)
            let thing = start.appending(path: name)
            if isFolder { try files.createDirectory(at: thing, withIntermediateDirectories: true) }
            try Data("\(number)".utf8).write(to: isFolder ? thing.appending(path: "inside") : thing)
            expected += isCopy ? ["\(number)", "\(number)"] : ["\(number)"]
            let goal = goals[number % 2]
            do { _ = try FileMover.put(thing, into: goal, copy: isCopy, newName: false) } catch FileMover.Problem.exists { _ = try FileMover.put(thing, into: goal, copy: isCopy, newName: true) }
            #expect(files.fileExists(atPath: thing.path) == isCopy)
        }
        #expect(try contents() == expected.sorted())
    }
}
