import AppKit
import QuickLookThumbnailing

/// A folder in the Dock can look like a stack of its first files instead of a folder, as in Apple's Dock.
final class FolderStacks {
    static let shared = FolderStacks()

    /// The stack that is ready to be shown. `version` changes with every new picture.
    private var stacks: [String: (version: Int, picture: NSImage?)] = [:]
    private var watchers: [String: DispatchSourceFileSystemObject] = [:], loading: [String: Task<Void, Never>] = [:]

    /// Until the files are read, and for an empty folder, there is no stack and the folder itself is shown.
    func stack(of path: String) -> (version: Int, picture: NSImage?) {
        if watchers[path] == nil {
            watch(path)
            // Tried again each time, because a folder that is missing now can come back.
            if watchers[path] != nil || loading[path] == nil { load(path) }
        }
        return stacks[path] ?? (0, nil)
    }

    /// Reads again, because the order has changed.
    func reload(_ path: String) { if watchers[path] != nil { load(path) } }

    private func watch(_ path: String) {
        let folder = open(path, O_EVTONLY)
        guard folder >= 0 else { return }
        let watcher = DispatchSource.makeFileSystemObjectSource(fileDescriptor: folder, eventMask: [.write, .delete, .rename], queue: .main)
        watcher.setEventHandler { MainActor.assumeIsolated {
            // Deleted or renamed: another folder may take its place, and this one says nothing about it.
            if !watcher.data.isDisjoint(with: [.delete, .rename]) { FolderStacks.shared.watchers.removeValue(forKey: path)?.cancel(); FolderStacks.shared.watch(path) }
            FolderStacks.shared.load(path)
        } }
        watcher.setCancelHandler { Darwin.close(folder) }
        watcher.activate()
        watchers[path] = watcher
    }

    private func load(_ path: String) {
        loading[path]?.cancel()
        // No longer a stack, or no longer in the Dock.
        guard Choices.look(of: path) == .stack, Choices.folders.contains(path) else {
            watchers.removeValue(forKey: path)?.cancel()
            (stacks[path], loading[path]) = (nil, nil)
            return
        }
        loading[path] = Task {
            // A large copy changes the folder many times in a row.
            if stacks[path] != nil { try? await Task.sleep(for: .milliseconds(400)) }
            guard !Task.isCancelled else { return }
            let files = await FolderPanel.read(path, Choices.order(of: path)).prefix(3)
            var pictures: [NSImage] = []
            for file in files { pictures.append(await Self.picture(of: file)) }
            guard !Task.isCancelled else { return }
            stacks[path] = ((stacks[path]?.version ?? 0) + 1, pictures.isEmpty ? nil : Self.draw(pictures))
            NotificationCenter.default.post(name: .dockChanged, object: nil)
        }
    }

    private static func picture(of file: URL) async -> NSImage {
        let request = QLThumbnailGenerator.Request(fileAt: file, size: CGSize(width: 128, height: 128), scale: 2, representationTypes: .thumbnail)
        return (try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage) ?? NSWorkspace.shared.icon(forFile: file.path(percentEncoded: false))
    }

    /// The first file in front, the others peeking out above it.
    static func draw(_ pictures: [NSImage]) -> NSImage {
        let side: CGFloat = 256, picture = NSImage(size: NSSize(width: side, height: side))
        picture.lockFocus()
        for (index, one) in pictures.enumerated().reversed() where one.size.width > 0 && one.size.height > 0 {
            let room = side * (0.8 - 0.08 * CGFloat(index)), scale = room / max(one.size.width, one.size.height)
            let size = NSSize(width: one.size.width * scale, height: one.size.height * scale)
            one.draw(in: NSRect(x: (side - size.width) / 2, y: side * (0.06 + 0.13 * CGFloat(index)), width: size.width, height: size.height))
        }
        picture.unlockFocus()
        return picture
    }
}
