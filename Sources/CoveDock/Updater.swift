import AppKit
import DockCore
import SwiftUI

/// Keeps Cove Dock up to date. New versions are fetched quietly and change places with the old one when it quits.
final class Updater: ObservableObject {
    enum State: Equatable { case idle, checking, upToDate, loading(String), ready(String), failed(String) }

    static let shared = Updater()
    static let setting = "AutomaticUpdates"

    @Published private(set) var state = State.idle
    private var staged: URL?
    private var restarts = false
    private var timer: Task<Void, Never>?
    private let app = Bundle.main.bundleURL

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?" }

    /// Why this copy can't update itself, if so. Copies built from the source never replace themselves.
    var obstacle: String? {
        if Bundle.main.object(forInfoDictionaryKey: "CoveUpdates") as? Bool != true { return text("This copy was built from the source and doesn't update itself.") }
        if app.path.contains("/AppTranslocation/") || !FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) || !FileManager.default.isWritableFile(atPath: app.path) {
            return text("Move Cove Dock to the Applications folder, so that it can update itself.")
        }
        return nil
    }

    var isBusy: Bool {
        switch state {
        case .checking, .loading: true
        default: false
        }
    }

    /// One line for the settings.
    var summary: String {
        if let obstacle { return obstacle }
        return switch state {
        case .idle: text("Ready to check for updates.")
        case .checking: text("Checking …")
        case .upToDate: text("You have the newest version.")
        case .loading(let version): text("Loading version %@ …", version)
        case .ready(let version): text("Version %@ is ready.", version)
        case .failed(let reason): reason
        }
    }

    private var updates: Updates {
        // Only for trying it out. The signature is checked all the same.
        guard let other = ProcessInfo.processInfo.environment["COVE_UPDATE_SOURCE"].flatMap(URL.init(string:)) else { return .standard }
        return .standard.from(other)
    }

    /// Soon after the start, then once a day.
    func start() {
        guard timer == nil, obstacle == nil else { return }
        timer = Task {
            try? await Task.sleep(for: .seconds(5))
            while !Task.isCancelled {
                if Choices.isOn(Self.setting) { await check(quietly: true) }
                try? await Task.sleep(for: .seconds(24 * 3600))
            }
        }
    }

    /// Without being asked for, a missing connection is no news.
    func check(quietly: Bool = false) async {
        guard obstacle == nil, staged == nil, state != .checking else { return }
        if case .loading = state { return }
        state = .checking
        do {
            guard let release = try await updates.newest(after: Self.version) else { state = .upToDate; return }
            state = .loading(release.version)
            staged = try await updates.prepare(release, for: app)
            state = .ready(release.version)
        } catch {
            if quietly, error is URLError { state = .idle; return }
            state = .failed(error is Updates.Problem ? text("The update is not genuine or is damaged. Nothing was changed.") : text("The update could not be loaded: %@", error.localizedDescription))
        }
    }

    /// The version that waits for a restart.
    var ready: String? { if case .ready(let version) = state { version } else { nil } }

    func restart() {
        guard staged != nil else { return }
        restarts = true
        NSApp.terminate(nil)
    }

    /// The very last thing before the end.
    func finish() {
        guard let staged else { return }
        self.staged = nil
        do { try Updates.exchange(app, with: staged) } catch { NSLog("Cove Dock: the update could not be installed: %@", "\(error)") }
        if restarts { Updates.reopen(app) }
    }
}

struct UpdateSettings: View {
    @ObservedObject private var updater = Updater.shared
    @AppStorage(Updater.setting) private var updatesItself = true

    var body: some View {
        Section(text("Updates")) {
            Toggle(isOn: $updatesItself) {
                Text(text("Keep Cove Dock up to date"))
                Text(text("Looks on GitHub once a day. A new version is loaded in the background and used after the next restart."))
            }
            .disabled(updater.obstacle != nil)
            LabeledContent {
                if updater.ready != nil { Button(text("Restart Now")) { updater.restart() } }
                else if updater.isBusy { ProgressView().controlSize(.small) }
                else { Button(text("Check Now")) { Task { await updater.check() } }.disabled(updater.obstacle != nil) }
            } label: {
                Text(verbatim: "Cove Dock \(Updater.version)")
                Text(updater.summary)
            }
        }
    }
}
