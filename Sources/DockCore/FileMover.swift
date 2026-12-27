import Foundation

/// Files dropped on a folder in the Dock. Nothing is ever replaced: whoever calls this decides what happens to names that exist.
public enum FileMover {
    public enum Problem: Error, Equatable { case exists, intoItself }

    /// Inside one disk files move, to another disk they are copied, as everywhere on the Mac.
    public static func moves(_ file: URL, to folder: URL) -> Bool {
        func disk(_ url: URL) -> (any NSObjectProtocol)? { (try? url.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? any NSObjectProtocol }
        guard let one = disk(file), let other = disk(folder) else { return false }
        return one.isEqual(other)
    }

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
        // Both refuse to replace anything, even if it appeared just now.
        if copy { try files.copyItem(at: file, to: place) } else { try files.moveItem(at: file, to: place) }
        return place
    }
}
