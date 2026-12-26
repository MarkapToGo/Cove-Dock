import AppKit
import DockCore

/// Apps that open when the user logs in. macOS keeps this list to itself, but System Events may change it
/// after the user allowed it once. Until then nothing is asked, and no entry has a check mark.
final class LoginItems {
    static let shared = LoginItems()
    private(set) var paths: Set<String> = []

    func contains(_ app: DockApp) -> Bool { paths.contains(app.path) }

    func toggle(_ app: DockApp) {
        let path = Self.quoted(app.path)
        let change = contains(app) ? "delete (every login item whose path is \(path))" : "make login item at end with properties {path:\(path), hidden:false}"
        Task {
            let (paths, problem) = await Self.run("tell application \"System Events\"\n\(change)\nget path of every login item\nend tell")
            if let paths { self.paths = Set(paths) } else { DockActions.alert(text("This could not be changed."), problem ?? "", [text("OK")]) }
        }
    }

    /// Only if this was allowed before, so that no question comes out of nowhere.
    func refresh() {
        Task {
            guard await Self.isAllowed(), let paths = await Self.run("tell application \"System Events\" to get path of every login item").0 else { return }
            self.paths = Set(paths)
        }
    }

    nonisolated static func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    @concurrent private nonisolated static func isAllowed() async -> Bool {
        let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.systemevents")
        guard let address = target.aeDesc else { return false }
        return AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, false) == noErr
    }

    @concurrent private nonisolated static func run(_ source: String) async -> ([String]?, String?) {
        var problem: NSDictionary?
        guard let answer = NSAppleScript(source: source)?.executeAndReturnError(&problem), problem == nil else { return (nil, problem?[NSAppleScript.errorMessage] as? String) }
        guard answer.numberOfItems > 0 else { return ([], nil) }
        return ((1...answer.numberOfItems).compactMap { answer.atIndex($0)?.stringValue }, nil)
    }
}
