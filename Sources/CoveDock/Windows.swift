import AppKit
import DockCore
import ScreenCaptureKit

/// The windows of other apps. macOS only shows them to apps that the user allowed under Accessibility.
/// Without that, everything else works, and a click on an app still brings back its shrunk window.
final class Windows {
    static let shared = Windows()

    struct Item { var id: Int, title: String, isShrunk: Bool, isFront: Bool, element: AXUIElement }

    private(set) var shrunk: [DockWindow] = []
    private(set) var pictures: [Int: NSImage] = [:]
    private var elements: [Int: AXUIElement] = [:]
    private var observers: [pid_t: AXObserver] = [:]
    private var scan: Task<Void, Never>?
    private typealias Number = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private nonisolated static let number = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow").map { unsafeBitCast($0, to: Number.self) }

    static var isAllowed: Bool { AXIsProcessTrusted() }
    static func ask() { AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }

    private nonisolated static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private nonisolated static func application(_ process: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(process)
        // An app that hangs must not hold up the Dock.
        AXUIElementSetMessagingTimeout(app, 0.25)
        return app
    }

    // MARK: Shrunk windows

    /// Looks again soon. Many calls in a row lead to one look.
    func update() {
        guard Self.isAllowed else { return }
        scan?.cancel()
        scan = Task {
            try? await Task.sleep(for: .milliseconds(120))
            if Task.isCancelled { return }
            let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
            for app in apps { observe(app.processIdentifier) }
            let ask: [(pid_t, DockApp)] = apps.compactMap { app in app.bundleIdentifier.map { (app.processIdentifier, DockApp(id: $0, path: app.bundleURL?.path(percentEncoded: false) ?? "")) } }
            let found = await Self.find(ask)
            if Task.isCancelled { return }
            let new = found.map(\.0)
            // In the order in which they were shrunk.
            let kept = shrunk.filter(new.contains), added = new.filter { !shrunk.contains($0) }
            elements = Dictionary(found.map { ($0.0.id, $0.1.element) }) { first, _ in first }
            guard kept + added != shrunk else { return }
            shrunk = kept + added
            pictures = pictures.filter { elements[$0.key] != nil }
            NotificationCenter.default.post(name: .dockChanged, object: nil)
            if !added.isEmpty { await takePictures(added) }
        }
    }

    private nonisolated struct Found: @unchecked Sendable { var element: AXUIElement }

    @concurrent private nonisolated static func find(_ apps: [(pid_t, DockApp)]) async -> [(DockWindow, Found)] {
        apps.flatMap { process, app -> [(DockWindow, Found)] in
            (value(application(process), "AXWindows") as? [AXUIElement] ?? []).compactMap { window in
                guard value(window, "AXMinimized") as? Bool == true else { return nil }
                var id: CGWindowID = 0
                guard let number, number(window, &id) == .success else { return nil }
                return (DockWindow(app: app, id: Int(id), title: value(window, "AXTitle") as? String ?? ""), Found(element: window))
            }
        }
    }

    private func observe(_ process: pid_t) {
        guard observers[process] == nil else { return }
        var observer: AXObserver?
        guard AXObserverCreate(process, { _, _, _, _ in MainActor.assumeIsolated { Windows.shared.update() } }, &observer) == .success, let observer else { return }
        let app = Self.application(process)
        for name in ["AXWindowMiniaturized", "AXWindowDeminiaturized", "AXUIElementDestroyed"] { AXObserverAddNotification(observer, app, name as CFString, nil) }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        observers[process] = observer
    }

    func forget(_ process: pid_t) {
        if let observer = observers.removeValue(forKey: process) { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        update()
    }

    func open(_ window: DockWindow) {
        guard let element = elements[window.id] else { return }
        AXUIElementSetAttributeValue(element, "AXMinimized" as CFString, kCFBooleanFalse)
        raise(element, window.app)
        update()
    }

    func close(_ window: DockWindow) {
        guard let element = elements[window.id], let button = Self.value(element, "AXCloseButton") else { return }
        AXUIElementPerformAction(button as! AXUIElement, "AXPress" as CFString)
        update()
    }

    func close(_ item: Item) {
        guard let button = Self.value(item.element, "AXCloseButton") else { return }
        AXUIElementPerformAction(button as! AXUIElement, "AXPress" as CFString)
        update()
    }

    private func raise(_ element: AXUIElement, _ app: DockApp) {
        AXUIElementPerformAction(element, "AXRaise" as CFString)
        OpenApps.shared.running(app)?.activate(options: [])
    }

    // MARK: Pictures of them

    static var maySeePictures: Bool { CGPreflightScreenCaptureAccess() }

    private func takePictures(_ windows: [DockWindow]) async {
        guard Self.maySeePictures, let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else { return }
        for window in windows { if let picture = await Self.picture(of: window.id, in: content) { pictures[window.id] = picture } }
        NotificationCenter.default.post(name: .picturesChanged, object: nil)
    }

    func picture(of item: Item) async -> NSImage? {
        guard item.id != 0, Self.maySeePictures, let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else { return nil }
        return await Self.picture(of: item.id, in: content)
    }

    private static func picture(of id: Int, in content: SCShareableContent) async -> NSImage? {
        guard let source = content.windows.first(where: { Int($0.windowID) == id }), source.frame.width > 1 else { return nil }
        let options = SCStreamConfiguration()
        let scale = min(1, 512 / max(source.frame.width, source.frame.height))
        options.width = Int(source.frame.width * scale)
        options.height = Int(source.frame.height * scale)
        options.showsCursor = false
        options.ignoreShadowsSingleWindow = true
        guard let picture = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: source), configuration: options) else { return nil }
        return NSImage(cgImage: picture, size: NSSize(width: picture.width, height: picture.height))
    }

    // MARK: For the menu of an app

    func list(of app: NSRunningApplication) -> [Item] {
        guard Self.isAllowed else { return [] }
        let element = Self.application(app.processIdentifier)
        let front = Self.value(element, "AXMainWindow")
        return (Self.value(element, "AXWindows") as? [AXUIElement] ?? []).compactMap { window in
            guard let title = Self.value(window, "AXTitle") as? String, !title.isEmpty, Self.value(window, "AXSubrole") as? String == "AXStandardWindow" else { return nil }
            var id: CGWindowID = 0
            if let number = Self.number { _ = number(window, &id) }
            return Item(id: Int(id), title: title, isShrunk: Self.value(window, "AXMinimized") as? Bool == true, isFront: app.isActive && front.map { CFEqual($0, window) } == true, element: window)
        }
    }

    func show(_ item: Item, of app: DockApp) {
        if item.isShrunk { AXUIElementSetAttributeValue(item.element, "AXMinimized" as CFString, kCFBooleanFalse) }
        raise(item.element, app)
        update()
    }

    /// Entries of the File menu that make something new, such as "New Window". Apps give their own Dock entries only to
    /// Apple's Dock, but these do the same.
    func newEntries(of app: NSRunningApplication) -> [(title: String, press: () -> Void)] {
        guard Self.isAllowed, let bar = Self.value(Self.application(app.processIdentifier), "AXMenuBar"),
              let menus = Self.value(bar as! AXUIElement, "AXChildren") as? [AXUIElement], menus.count > 2,
              let menu = (Self.value(menus[2], "AXChildren") as? [AXUIElement])?.first else { return [] }
        return (Self.value(menu, "AXChildren") as? [AXUIElement] ?? []).prefix(8).compactMap { item in
            // Everything on the N key, with or without other keys.
            guard (Self.value(item, "AXMenuItemCmdChar") as? String)?.uppercased() == "N", Self.value(item, "AXEnabled") as? Bool == true, let title = Self.value(item, "AXTitle") as? String else { return nil }
            return (title, {
                app.activate(options: [])
                AXUIElementPerformAction(item, "AXPress" as CFString)
            })
        }
    }
}

extension Notification.Name { static let picturesChanged = Notification.Name("PicturesChanged") }
