import AppKit
import DockCore

/// What happens after something was clicked, moved or dropped in the Dock.
enum DockActions {
    static func click(_ entry: DockEntry, _ keys: NSEvent.ModifierFlags, icon: NSRect, dock: DockController) {
        Previews.shared.dismiss(entry)
        if case .folder(let path) = entry, !keys.contains(.command), OpenApps.isFolder(path) {} else { FolderPanel.shared.close() }
        // Command shows where something is, as in Apple's Dock.
        if keys.contains(.command), !keys.contains(.option) { return reveal(entry) }
        if case .folder(let path) = entry, OpenApps.isFolder(path) { return FolderPanel.shared.toggle(path, icon: icon, dock: dock) }
        if case .app(let app) = entry, Choices.isOn(Choices.clickAgainKey), keys.isDisjoint(with: [.command, .option, .control, .shift]),
           let running = OpenApps.shared.running(app), Windows.shared.clickedAgain(running) { return }
        let front = NSWorkspace.shared.frontmostApplication
        OpenApps.shared.click(entry)
        guard case .app(let app) = entry, keys.contains(.option) else { return }
        // Option hides the app that was in front, together with Command all others.
        if keys.contains(.command) { hideOthers(app) } else if front?.processIdentifier != OpenApps.shared.running(app)?.processIdentifier { front?.hide() }
    }

    static func hideOthers(_ app: DockApp) {
        let own = OpenApps.shared.running(app)?.processIdentifier
        for other in NSWorkspace.shared.runningApplications where other.activationPolicy == .regular && other.processIdentifier != own { other.hide() }
    }

    static func forceQuit(_ app: NSRunningApplication, _ name: String, asks: Bool = true) {
        Previews.shared.dismiss(nil)
        if !asks || alert(String(format: text("Force “%@” to quit?"), name), text("Unsaved changes are lost."), [text("Cancel"), text("Force Quit")]) == .alertSecondButtonReturn { app.forceTerminate() }
    }

    static func reveal(_ entry: DockEntry) {
        switch entry {
        case .app(let app): OpenApps.shared.show(URL(filePath: app.path).deletingLastPathComponent())
        case .folder(let path): OpenApps.shared.show(URL(filePath: path).deletingLastPathComponent())
        case .window(let window): OpenApps.shared.show(URL(filePath: window.app.path).deletingLastPathComponent())
        case .drive, .trash, .separator: OpenApps.shared.click(entry)
        }
    }

    static func changed(_ moved: DockEntry, _ entries: [DockEntry], _ isRemoved: Bool) {
        switch moved {
        case .app(let app):
            Choices.kept = isRemoved ? Choices.kept.filter { $0.id != app.id } : DockEntry.kept(after: moved, in: entries, before: Choices.kept)
            if isRemoved { Choices.recent.removeAll { $0.id == app.id } }
        case .folder(let path):
            Choices.folders = isRemoved ? Choices.folders.filter { $0 != path } : entries.compactMap { if case .folder(let path) = $0 { path } else { nil } }
        case .drive, .window, .trash, .separator: break
        }
        NotificationCenter.default.post(name: .dockChanged, object: nil)
    }

    /// Files are held over something: folders open, and an app shows its windows, so that the files can be let go there.
    static func sprang(_ entry: DockEntry) {
        switch entry {
        case .folder, .drive, .trash: OpenApps.shared.click(entry)
        case .app(let app):
            if let running = OpenApps.shared.running(app) { showWindows(of: running) }
        case .window, .separator: break
        }
    }

    static func showWindows(of app: NSRunningApplication) {
        Previews.shared.dismiss(nil)
        app.activate(options: [])
        // The app has to be in front first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { Expose.windowsOfFrontApp() }
    }

    // MARK: Files

    static func dropped(_ files: [URL], _ entry: DockEntry, _ operation: NSDragOperation) {
        switch entry {
        case .app(let app): OpenApps.shared.open(files, with: app)
        case .folder(let path), .drive(let path): put(files, into: URL(filePath: path, directoryHint: .isDirectory), copy: operation == .copy)
        case .trash: if operation != .delete { trash(files) }
        case .window, .separator: break
        }
    }

    private static func put(_ files: [URL], into folder: URL, copy: Bool) {
        Task {
            var failed: [String] = []
            for file in files {
                do { try await move(file, folder, copy, false) } catch FileMover.Problem.exists {
                    let question = alert(String(format: text("“%@” already exists in “%@”."), file.lastPathComponent, FileManager.default.displayName(atPath: folder.path)), text("Nothing is replaced. You can keep both."), [text("Keep Both"), text("Skip")])
                    guard question == .alertFirstButtonReturn else { continue }
                    do { try await move(file, folder, copy, true) } catch { failed.append(file.lastPathComponent) }
                } catch { failed.append(file.lastPathComponent) }
            }
            if !failed.isEmpty { alert(text("Some files could not be moved."), failed.joined(separator: "\n"), [text("OK")]) }
        }
    }

    @concurrent private static func move(_ file: URL, _ folder: URL, _ copy: Bool, _ newName: Bool) async throws { try FileMover.put(file, into: folder, copy: copy, newName: newName) }

    /// Files go to the Trash, where Put Back works. Disks are ejected.
    private static func trash(_ files: [URL]) {
        func path(_ file: URL) -> String { let path = file.path(percentEncoded: false); return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path }
        // Known ones are not asked: a server that doesn't answer would hold up the Dock.
        let all = Drives.shared.all, disks = files.filter { file in all.contains { $0.path == path(file) } || (try? file.resourceValues(forKeys: [.isVolumeKey]))?.isVolume == true }
        let others = files.filter { !disks.contains($0) }, paths = disks.map(path)
        // Let the drag end first. There may be a question.
        if !paths.isEmpty { Task { for one in Drives.once(paths, in: all) { Drives.shared.eject(one, chosen: paths) } } }
        if !others.isEmpty {
            NSWorkspace.shared.recycle(others) { _, problem in
                Task { @MainActor in
                    if let problem { alert(text("Some files could not be moved to the Trash."), problem.localizedDescription, [text("OK")]) }
                    NotificationCenter.default.post(name: .dockChanged, object: nil)
                }
            }
        }
    }

    /// Finder does the emptying, after a question. macOS asks once whether this Dock may tell Finder to do so.
    static func emptyTrash() {
        guard alert(text("Empty the Trash?"), text("Everything in it is deleted for good. This cannot be undone."), [text("Cancel"), text("Empty Trash")], warning: true) == .alertSecondButtonReturn else { return }
        Task {
            let problem = await tellFinderToEmpty()
            if let problem { alert(text("The Trash could not be emptied."), problem, [text("OK")]) }
            NotificationCenter.default.post(name: .dockChanged, object: nil)
        }
    }

    @concurrent private static func tellFinderToEmpty() async -> String? {
        var problem: NSDictionary?
        NSAppleScript(source: "tell application id \"com.apple.finder\" to empty trash")?.executeAndReturnError(&problem)
        return problem?[NSAppleScript.errorMessage] as? String
    }

    @discardableResult
    static func alert(_ title: String, _ message: String, _ buttons: [String], warning: Bool = false) -> NSApplication.ModalResponse {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        if warning { alert.alertStyle = .critical }
        for button in buttons { alert.addButton(withTitle: button) }
        NSApp.activate()
        return alert.runModal()
    }
}
