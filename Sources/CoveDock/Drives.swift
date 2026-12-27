import AppKit
import DiskArbitration

/// Connected drives stand in the Dock, because without Finder there is no other place for them on the screen.
final class Drives {
    static let shared = Drives()

    nonisolated struct Drive: Equatable, Sendable {
        /// `id` stays the same when the drive is connected again. `device` is the same for all volumes on one disk.
        var path: String, id: String, device: String?, isLocal = true
    }

    private(set) var all: [Drive] = []
    /// Those that stand in the Dock.
    var paths: [String] {
        guard Choices.isOn(Choices.drivesKey) else { return [] }
        let hidden = Choices.hiddenDrives
        return all.filter { !hidden.contains($0.id) }.map(\.path)
    }
    private var look: Task<Void, Never>?

    func start() {
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(update), name: name, object: nil)
        }
        update()
    }

    @objc private func update() {
        look?.cancel()
        look = Task {
            let found = await Self.find()
            guard !Task.isCancelled, found != all else { return }
            all = found
            NotificationCenter.default.post(name: .dockChanged, object: nil)
        }
    }

    /// Not on the main thread: a server that does not answer would hold up the Dock.
    @concurrent private nonisolated static func find() async -> [Drive] {
        let keys: Set<URLResourceKey> = [.volumeIsRootFileSystemKey, .volumeIsBrowsableKey, .volumeIsLocalKey, .volumeIsInternalKey, .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeUUIDStringKey]
        let session = DASessionCreate(nil)
        return (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: .skipHiddenVolumes) ?? []).compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys), belongs(values) else { return nil }
            let path = url.path(percentEncoded: false), isLocal = values.volumeIsLocal != false
            let disk = isLocal ? session.flatMap { DADiskCreateFromVolumePath(nil, $0, url as CFURL) } : nil
            let device = disk.flatMap { DADiskCopyDescription($0) as? [CFString: Any] }?[kDADiskDescriptionDevicePathKey] as? String
            return Drive(path: path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path, id: values.volumeUUIDString ?? path, device: device, isLocal: isLocal)
        }
    }

    /// Everything that can be taken away again: sticks, disks, disk images and servers, as in the sidebar of Cove.
    private nonisolated static func belongs(_ drive: URLResourceValues) -> Bool {
        drive.volumeIsRootFileSystem != true && drive.volumeIsBrowsable != false
            && (drive.volumeIsLocal == false || drive.volumeIsEjectable == true || drive.volumeIsRemovable == true || drive.volumeIsInternal != true)
    }

    /// The other volumes on the same disk. They would go as well.
    static func others(_ path: String, in all: [Drive]) -> [Drive] {
        guard let drive = all.first(where: { $0.path == path }), let device = drive.device else { return [] }
        return all.filter { $0.path != path && $0.device == device }
    }

    /// One of each disk, because the others on it go along.
    static func once(_ paths: [String], in all: [Drive]) -> [String] {
        paths.enumerated().filter { index, path in !others(path, in: all).contains { paths[..<index].contains($0.path) } }.map(\.element)
    }

    /// Nobody has to be asked about those that are `chosen` as well.
    func eject(_ path: String, chosen: [String] = []) {
        let name = OpenApps.shared.displayName(path), others = Self.others(path, in: all).filter { !chosen.contains($0.path) }
        // A volume that doesn't stand here goes alone. Others on its disk could not be asked about.
        var isWhole = all.first { $0.path == path }?.isLocal == true
        if !others.isEmpty {
            let names = others.map { OpenApps.shared.displayName($0.path) }.joined(separator: ", ")
            switch DockActions.alert(text("Eject everything on this disk?"), String(format: text("These are on the same disk as “%@”: %@"), name, names), [text("Eject All"), text("Cancel"), String(format: text("Only “%@”"), name)]) {
            case .alertFirstButtonReturn: break
            case .alertThirdButtonReturn: isWhole = false
            default: return
            }
        }
        Task {
            if await Self.unmount(path, isWhole: isWhole) == nil { return }
            DockActions.alert(text("Some disks could not be ejected."), String(format: text("“%@” is still in use. Close its files and try again."), name), [text("OK")])
        }
    }

    /// Never by force, so nothing that is still being written gets lost.
    static func unmount(_ path: String, isWhole: Bool) async -> (any Error)? {
        do {
            try await FileManager.default.unmountVolume(at: URL(filePath: path, directoryHint: .isDirectory), options: isWhole ? [.withoutUI, .allPartitionsAndEjectDisk] : .withoutUI)
            return nil
        } catch { return error }
    }

    func hide(_ path: String) {
        guard let drive = all.first(where: { $0.path == path }) else { return }
        Choices.hiddenDrives.append(drive.id)
    }
}
