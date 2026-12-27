import Foundation

/// Files dropped on a folder in the Dock. Nothing is ever replaced: whoever calls this decides what happens to names that exist.
public enum FileMover {
    public enum Problem: Error, Equatable { case exists, intoItself }

    /// Inside one disk files move, to another disk they are copied, as everywhere on the Mac.
    public static func moves(_ file: URL, to folder: URL) -> Bool {
        func disk(_ url: URL) -> (any NSObjectProtocol)? { (try? url.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? any NSObjectProtocol }
        // A link such as Downloads can lead to another disk. That one counts.
        guard let one = disk(file), let other = disk(folder.resolvingSymlinksInPath()) else { return false }
        return one.isEqual(other)
    }

    /// Of several, one from another disk is enough: copying takes nothing away.
    public static func moves(_ files: [URL], to folder: URL) -> Bool { !files.isEmpty && files.allSatisfy { moves($0, to: folder) } }

    /// With `newName`, a number is added until the name is free.
    @discardableResult
    public static func put(_ file: URL, into folder: URL, copy: Bool, newName: Bool = false) throws -> URL {
        let files = FileManager.default
        let source = file.standardizedFileURL.resolvingSymlinksInPath().path, target = folder.standardizedFileURL.resolvingSymlinksInPath().path
        guard target != source, !target.hasPrefix(source + "/") else { throw Problem.intoItself }
        // Already there: moving does nothing.
        if !copy, file.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath().path == target { return file }
        var place = folder.appending(path: file.lastPathComponent)
        var number = 2
        while (try? files.attributesOfItem(atPath: place.path)) != nil {
            guard newName else { throw Problem.exists }
            // The dot in the name of a folder such as "Version 1.2" is no ending.
            let facts = try? file.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]), isFolder = facts?.isDirectory == true && facts?.isPackage != true
            let ending = isFolder ? "" : file.pathExtension, name = isFolder ? file.lastPathComponent : file.deletingPathExtension().lastPathComponent
            place = folder.appending(path: "\(name) \(number)" + (ending.isEmpty ? "" : "." + ending))
            number += 1
        }
        // Moving refuses to replace anything, even if it appeared just now.
        if !copy, moves(file, to: folder) { try files.moveItem(at: file, to: place); return place }
        // Copied under a hidden name first. If the disk is full or pulled out, no half folder looks like the whole one.
        let work = folder.appending(path: ".cove-\(UUID().uuidString)")
        do {
            try files.copyItem(at: file, to: work)
            try files.moveItem(at: work, to: place)
        } catch {
            try? files.removeItem(at: work)
            throw error
        }
        if !copy { try files.removeItem(at: file) }
        return place
    }
}
