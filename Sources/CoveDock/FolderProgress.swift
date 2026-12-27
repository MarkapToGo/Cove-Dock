import Foundation

/// Downloads and copies tell macOS how far they are. Folders in the Dock show it as a bar.
final class FolderProgress {
    static let shared = FolderProgress()

    private var subscribers: [String: Any] = [:]
    private var running: [String: [UUID: Double]] = [:]
    /// Those that are over. A step of them can still arrive after the end, because both come from other threads.
    private var ended: Set<UUID> = []

    /// Follows exactly these folders. It costs nothing as long as nothing is loading.
    func follow(_ folders: [String]) {
        for path in subscribers.keys where !folders.contains(path) {
            if let subscriber = subscribers.removeValue(forKey: path) { Progress.removeSubscriber(subscriber) }
            running[path] = nil
        }
        for path in folders where subscribers[path] == nil {
            // macOS calls this on threads of its own.
            subscribers[path] = Progress.addSubscriber(forFileURL: URL(filePath: path, directoryHint: .isDirectory)) { @Sendable progress in
                let id = UUID()
                let watcher = progress.observe(\.fractionCompleted, options: .initial) { @Sendable progress, _ in
                    let done = progress.isIndeterminate ? 0 : progress.fractionCompleted
                    Task { @MainActor in FolderProgress.shared.set(path, id, done) }
                }
                return { @Sendable in
                    watcher.invalidate()
                    Task { @MainActor in FolderProgress.shared.set(path, id, nil) }
                }
            }
        }
    }

    /// 0 to 1, all files of the folder together. Nothing if none is loading.
    func value(of path: String) -> Double? {
        guard let all = running[path], !all.isEmpty else { return nil }
        return min(max(all.values.reduce(0, +) / Double(all.count), 0), 1)
    }

    func set(_ path: String, _ id: UUID, _ done: Double?) {
        let before = value(of: path)
        if let done {
            guard !ended.contains(id), subscribers[path] != nil else { return }
            running[path, default: [:]][id] = done
        } else {
            running[path]?[id] = nil
            ended.insert(id)
        }
        let now = value(of: path)
        // Hundreds of tiny steps would draw the Dock hundreds of times.
        if (before == nil) != (now == nil) || Int((before ?? 0) * 100) != Int((now ?? 0) * 100) { NotificationCenter.default.post(name: .progressChanged, object: nil) }
    }
}

extension Notification.Name { static let progressChanged = Notification.Name("ProgressChanged") }
