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
            let keys = FolderKeys(), content = FolderContent(folder: URL(filePath: "/System/Applications"), files: files, view: view, room: 700, total: files.count, keys: keys) { _ in }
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

    /// DOCK_PREVIEWS=<seconds>. The windows of the apps that are open now, shown again and again. Nothing is clicked. Needs Screen Recording.
    @Test(.enabled(if: value("DOCK_PREVIEWS") != nil)) func previewsOfOpenApps() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        Choices.prepare()
        OpenApps.shared.start()
        try #require(Windows.maySeePictures)
        let dock = DockController(screen: try #require(NSScreen.screens.first)), area = NSScreen.screens[0].frame, before = NSApp.windows.count
        let entries = OpenApps.shared.open.filter { !DockEntry.left.contains($0.id) }.map(DockEntry.app)
        final class Weak { weak var view: NSView?; init(_ view: NSView) { self.view = view } }
        let size = UserDefaults.standard.object(forKey: Choices.previewHeightKey)
        defer { UserDefaults.standard.set(size, forKey: Choices.previewHeightKey) }
        var seen: [ObjectIdentifier: Weak] = [:], opened: Set<DockEntry> = [], count = 0
        let end = Date.now.addingTimeInterval(Double(Self.value("DOCK_PREVIEWS") ?? "") ?? 20)
        while Date.now < end {
            let entry = try #require(entries.randomElement())
            UserDefaults.standard.set([0.0, 100, 130, 180].randomElement()!, forKey: Choices.previewHeightKey)
            Previews.shared.hover(entry, icon: NSRect(x: .random(in: area.minX...area.maxX - 70), y: area.minY + 10, width: 70, height: 70), dock: dock)
            try await Task.sleep(for: .milliseconds(Int.random(in: 0...1800)))
            for panel in NSApp.windows where panel.isVisible {
                guard let host = panel.contentView as? PreviewHost<PreviewContent> else { continue }
                if seen[ObjectIdentifier(host)]?.view == nil { seen[ObjectIdentifier(host)] = Weak(host); count += 1 }
                opened.insert(entry)
                #expect(NSScreen.screens[0].visibleFrame.contains(panel.frame))
            }
            switch Int.random(in: 0..<4) {
            case 0: Previews.shared.hover(nil, icon: .zero, dock: dock)
            case 1: Previews.shared.dismiss(entry)
            case 2: Previews.shared.dismiss(nil)
            default: break
            }
            #expect(NSApp.windows.count { $0.isVisible && $0.contentView is PreviewHost<PreviewContent> } <= 2, "one, and one that fades out")
        }
        Previews.shared.dismiss(nil)
        try await Task.sleep(for: .seconds(1))
        print("previews: \(count) of \(opened.count) apps, left \(seen.values.count { $0.view != nil }), windows \(before) → \(NSApp.windows.count)")
        #expect(!opened.isEmpty && seen.values.count { $0.view != nil } <= 1 && !dock.view.isBusy)
        dock.close()
    }

    /// DOCK_WHOLE=<seconds>. Whole Docks on the real screens: keyboard, open folders, changed settings and rebuilt Docks in a random order.
    @Test(.enabled(if: value("DOCK_WHOLE") != nil)) func wholeDocksSurviveAnything() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        Choices.prepare()
        let store = UserDefaults.standard, keys = [Choices.tileKey, Choices.growsKey, Choices.largestKey, Choices.sideKey, Choices.hidesKey, "Folders"], before = keys.map { store.object(forKey: $0) }
        defer { for (key, value) in zip(keys, before) { store.set(value, forKey: key) } }
        store.set(["/System/Applications", "/usr", "/etc/hosts", "/not/there"], forKey: "Folders")
        let windows = NSApp.windows.count
        var docks = NSScreen.screens.map(DockController.init), counts: [Int: Int] = [:]
        let end = Date.now.addingTimeInterval(Double(Self.value("DOCK_WHOLE") ?? "") ?? 20)
        while Date.now < end {
            let kind = Int.random(in: 0..<9), dock = try #require(docks.randomElement()), frame = NSScreen.screens.randomElement()!.frame
            counts[kind, default: 0] += 1
            switch kind {
            case 0: dock.takeKeys()
            case 1: dock.giveKeys()
            case 2: for _ in 0..<5 { for one in docks { one.pointerMoved(to: NSPoint(x: .random(in: frame.minX...frame.maxX), y: frame.minY + .random(in: 0...150)), hides: store.bool(forKey: Choices.hidesKey), grows: true) } }
            case 3: FolderPanel.shared.toggle(["/System/Applications", "/usr", "/not/there"].randomElement()!, icon: NSRect(x: frame.midX, y: frame.minY + 20, width: 60, height: 60), dock: dock)
            case 4: FolderPanel.shared.close()
            case 5:
                store.set(DockSide.allCases.randomElement()!.rawValue, forKey: Choices.sideKey)
                store.set(Double(Int.random(in: 16...128)), forKey: Choices.tileKey)
                store.set(Bool.random(), forKey: Choices.hidesKey)
                store.set(Bool.random(), forKey: Choices.growsKey)
                for one in docks { one.apply() }
            case 6:
                Previews.shared.dismiss(nil)
                FolderPanel.shared.close()
                for one in docks { one.close() }
                docks = NSScreen.screens.map(DockController.init)
            case 7: for one in docks { one.peek(.milliseconds(200)) }
            default: for one in docks { one.refresh() }
            }
            try await Task.sleep(for: .milliseconds(Int.random(in: 0...160)))
            #expect(docks.count(where: \.hasKeys) <= 1)
        }
        Previews.shared.dismiss(nil)
        FolderPanel.shared.close()
        for one in docks { one.close() }
        docks = []
        try await Task.sleep(for: .seconds(1))
        let left = NSApp.windows.filter(\.isVisible)
        #expect(left.isEmpty, "\(left)")
        print("whole: \(counts.sorted { $0.key < $1.key }.map(\.value)), windows \(windows) → \(NSApp.windows.count)")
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
