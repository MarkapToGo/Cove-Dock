import AppKit

/// A program can change its icon while it runs, as Minecraft does. It tells only Apple's Dock, and macOS has no way to ask for it.
/// For Java games the same picture is looked up in the files of the game, whichever launcher started it.
@MainActor final class GameIcons {
    static let shared = GameIcons()
    private var found: [pid_t: (ticket: UUID, icon: NSImage?)] = [:]
    private var folders: [pid_t: String] = [:]

    /// Nothing until the files were read, which happens beside the Dock: a slow drive or a question of macOS must not hold it up.
    func icon(of process: pid_t) -> NSImage? {
        if let known = found[process] { return known.icon }
        let ticket = UUID()
        found[process] = (ticket, nil)
        Task {
            let data = await Task.detached(priority: .userInitiated) { Self.start(of: process).flatMap(Self.picture) }.value
            guard found[process]?.ticket == ticket, let data, let icon = NSImage(data: data) else { return }
            found[process]?.icon = icon
            OpenApps.shared.drawAgain(process)
        }
        return nil
    }

    func forget(_ process: pid_t) {
        found[process] = nil
        folders[process] = nil
    }

    /// Where the program runs, which tells games apart.
    func folder(of process: pid_t) -> String? {
        if let known = folders[process] { return known }
        let folder = Self.start(of: process).map { URL(filePath: $0.folder).standardizedFileURL.path }
        folders[process] = folder
        return folder
    }

    // MARK: How the game was started

    nonisolated struct Start: Equatable {
        var folder: String, assets: String?, index: String?, isSnapshot = false, icon: String?

        /// Only these few words are taken. The others can hold the user's sign-in.
        init(folder: String, words: [String]) {
            func after(_ name: String) -> String? { words.firstIndex(of: name).flatMap { words.indices.contains($0 + 1) ? words[$0 + 1] : nil } }
            func full(_ path: String) -> String { path.hasPrefix("/") ? path : folder + "/" + path }
            self.folder = after("--gameDir").map(full) ?? folder
            assets = after("--assetsDir").map(full)
            index = after("--assetIndex")
            isSnapshot = after("--versionType") == "snapshot"
            let mark = "-Xdock:icon="
            icon = words.first { $0.hasPrefix(mark) }.map { full(String($0.dropFirst(mark.count))) }
        }
    }

    nonisolated static func start(of process: pid_t) -> Start? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(process, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let folder = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return Start(folder: folder, words: words(of: process))
    }

    /// The number of words, the program, some zeros, and then the words, each with a zero at its end. The environment after them is not read.
    nonisolated static func words(of process: pid_t) -> [String] {
        var name = [CTL_KERN, KERN_PROCARGS2, process], size = 0
        guard sysctl(&name, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&name, 3, &bytes, &size, nil, 0) == 0, size > 4 else { return [] }
        let count = Int(bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        var rest = bytes[4..<size].drop { $0 != 0 }.drop { $0 == 0 }, words: [String] = []
        while words.count < count, !rest.isEmpty {
            let word = rest.prefix { $0 != 0 }
            words.append(String(decoding: word, as: UTF8.self))
            rest = rest.dropFirst(word.count + 1)
        }
        return words
    }

    // MARK: Its icon

    /// In the order in which the last one to set it wins: the modpack, Minecraft, the launcher.
    nonisolated static func picture(_ start: Start) -> Data? {
        modpack(start.folder) ?? minecraft(start) ?? start.icon.flatMap(read)
    }

    /// Many modpacks set their icon with the mod FancyMenu.
    nonisolated private static func modpack(_ folder: String) -> Data? {
        guard let options = read(folder + "/config/fancymenu/options.txt").map({ String(decoding: $0, as: UTF8.self) }) else { return nil }
        func value(_ name: String) -> String? {
            options.split(whereSeparator: \.isNewline).first { $0.contains(":" + name + " ") }?.split(separator: "'", omittingEmptySubsequences: false).dropFirst().first.map(String.init)
        }
        guard value("show_custom_window_icon") == "true", let path = value("custom_window_icon_macos"), !path.isEmpty else { return nil }
        // Newer versions write where the file comes from in front of it.
        let place = path.replacing(/^\[source:[a-z]+\]/, with: "")
        return place.contains("..") ? nil : read(folder + "/" + place)
    }

    /// Minecraft keeps its files under their checksum. A list tells which is which.
    nonisolated private static func minecraft(_ start: Start) -> Data? {
        for (assets, list) in lists(start) {
            guard let data = read(list), let all = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["objects"] as? [String: [String: Any]] else { continue }
            let names = (start.isSnapshot ? ["icons/snapshot/minecraft.icns"] : []) + ["icons/minecraft.icns", "minecraft/icons/minecraft.icns"]
            for name in names {
                guard let sum = all[name]?["hash"] as? String, sum.count == 40, sum.allSatisfy(\.isHexDigit) else { continue }
                if let icon = read("\(assets)/objects/\(sum.prefix(2))/\(sum)") { return icon }
            }
        }
        return nil
    }

    /// Some launchers don't show in the start where the files are. Then they are near the folder of the game, the newest list first.
    nonisolated private static func lists(_ start: Start) -> [(assets: String, list: String)] {
        if let assets = start.assets, let index = start.index { return [(assets, "\(assets)/indexes/\(index).json")] }
        var folder = URL(filePath: start.folder).standardizedFileURL
        for _ in 0..<5 where folder.path != "/" {
            for place in ["assets", "meta/assets", "Install/assets"] {
                let assets = folder.appending(path: place)
                let lists = (try? FileManager.default.contentsOfDirectory(at: assets.appending(path: "indexes"), includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
                let sorted = lists.filter { $0.pathExtension == "json" }.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) }.sorted { $0.1 > $1.1 }
                if !sorted.isEmpty { return sorted.prefix(5).map { (assets.path(percentEncoded: false), $0.0.path(percentEncoded: false)) } }
            }
            folder.deleteLastPathComponent()
        }
        return []
    }

    nonisolated private static func read(_ path: String) -> Data? {
        guard let file = try? FileManager.default.attributesOfItem(atPath: URL(filePath: path).resolvingSymlinksInPath().path(percentEncoded: false)),
              file[.type] as? FileAttributeType == .typeRegular, (file[.size] as? Int ?? 0) < 30_000_000 else { return nil }
        return try? Data(contentsOf: URL(filePath: path))
    }
}
