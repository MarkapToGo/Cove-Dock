import AppKit
import DockCore
import SwiftUI
import Testing
@testable import CoveDock

/// These use the real screen for a few seconds, so they only run when asked for.
@MainActor struct RealTests {
    private nonisolated static func value(_ name: String) -> String? { ProcessInfo.processInfo.environment[name] }

    /// DOCK_KEYS=<folder for pictures>
    @Test(.enabled(if: value("DOCK_KEYS") != nil)) func theDockTakesTheKeysAndGivesThemBack() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        Choices.prepare()
        OpenApps.shared.start()
        let front = NSWorkspace.shared.frontmostApplication
        let dock = DockController(screen: try #require(NSScreen.screens.first))
        defer { dock.close() }
        dock.takeKeys()
        try await Task.sleep(for: .seconds(1))
        let panel = try #require(NSApp.windows.compactMap { $0 as? DockPanel }.first)
        #expect(panel.isKeyWindow && dock.hasKeys)
        func press(_ code: UInt16) throws {
            for kind in [NSEvent.EventType.keyDown, .keyUp] {
                NSApp.sendEvent(try #require(NSEvent.keyEvent(with: kind, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)))
            }
        }
        for _ in 0..<2 { try press(124); try await Task.sleep(for: .milliseconds(400)) }
        // Without the running app nothing draws it, so the time passes here by hand.
        let view = try #require(panel.firstResponder as? DockView)
        view.grows = true
        for frame in 0..<60 { view.advance(by: 1 / 60, at: CACurrentMediaTime() + Double(frame) / 60) }
        #expect(view.shownName != nil)
        let picture = Process()
        picture.executableURL = URL(filePath: "/usr/sbin/screencapture")
        picture.arguments = ["-x", "-R600,1140,1360,300", (Self.value("DOCK_KEYS") ?? "") + "/keys.png"]
        try picture.run()
        try await Task.sleep(for: .seconds(1))
        try press(53)
        try await Task.sleep(for: .milliseconds(500))
        #expect(!panel.isKeyWindow && !dock.hasKeys)
        // The app in use has stayed the one in use all the time.
        #expect(NSWorkspace.shared.frontmostApplication == front)
    }

    /// DOCK_FOLDERS=<folder for pictures>. A grid, a fan and a list with a file that was selected with the keyboard.
    @Test(.enabled(if: value("DOCK_FOLDERS") != nil)) func showOpenFolders() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let files = await FolderPanel.read("/System/Applications", .name)
        for view in [Choices.FolderView.grid, .fan, .list] {
            let keys = FolderKeys(), content = FolderContent(folder: URL(filePath: "/System/Applications"), files: files, view: view, room: 700, keys: keys) { _ in }
            let host = NSHostingView(rootView: content), window = NSPanel(contentRect: NSRect(origin: NSPoint(x: 900, y: 300), size: host.fittingSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.isOpaque = false
            window.backgroundColor = .clear
            window.level = .floating
            window.contentView = host
            window.orderFrontRegardless()
            try await Task.sleep(for: .milliseconds(500))
            for code: UInt16 in [125, 125, 125] + (view == .fan ? [126, 126] : view == .grid ? [125, 125, 125, 125, 125, 124] : [125, 125, 125, 125, 125, 125, 125, 125, 125, 125, 125, 125, 125, 125, 125, 125, 125, 125, 125]) {
                _ = keys.press(try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)), content)
            }
            try await Task.sleep(for: .milliseconds(700))
            let picture = Process()
            picture.executableURL = URL(filePath: "/usr/sbin/screencapture")
            picture.arguments = ["-x", "-o", "-l\(window.windowNumber)", (Self.value("DOCK_FOLDERS") ?? "") + "/open-\(view.rawValue).png"]
            try picture.run()
            picture.waitUntilExit()
            window.close()
        }
    }

    /// DOCK_SETTINGS=<folder for pictures>. The whole list at once, dark and light.
    @Test(.enabled(if: value("DOCK_SETTINGS") != nil)) func showTheSettings() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        Choices.prepare()
        for (name, look) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(height: 1290)))
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: look)
            window.setFrameOrigin(NSPoint(x: 700, y: 60))
            window.orderFrontRegardless()
            try await Task.sleep(for: .seconds(1))
            let picture = Process()
            picture.executableURL = URL(filePath: "/usr/sbin/screencapture")
            picture.arguments = ["-x", "-o", "-l\(window.windowNumber)", (Self.value("DOCK_SETTINGS") ?? "") + "/settings-\(name).png"]
            try picture.run()
            picture.waitUntilExit()
            window.close()
        }
    }

    /// DOCK_ASSIGN=<bundle identifier of a running throwaway app>. Its windows go to another desktop.
    @Test(.enabled(if: value("DOCK_ASSIGN") != nil)) func anAppGoesToItsDesktop() async throws {
        let id = try #require(Self.value("DOCK_ASSIGN")), app = try #require(NSRunningApplication.runningApplications(withBundleIdentifier: id).first)
        func screen() -> CGRect? {
            let all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
            let own = all.first { $0[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier && $0[kCGWindowName as String] as? String == "Assign test" }
            return (own?[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
        }
        let before = try #require(screen()), all = Desktops.all
        defer { UserDefaults.standard.removeObject(forKey: "Desktops") }
        UserDefaults.standard.set([id: "one " + (try #require(all.last)).name], forKey: "Desktops")
        Desktops.started(app)
        try await Task.sleep(for: .seconds(1))
        #expect(screen() != before)
        #expect(Desktops.goal(of: id) == .one(try #require(all.last).name) && Desktops.goal(of: "nothing") == .none)
    }
}
