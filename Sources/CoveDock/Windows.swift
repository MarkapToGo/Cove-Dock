import AppKit
import DockCore
import ScreenCaptureKit

/// The windows of other apps. macOS only shows them to apps that the user allowed under Accessibility.
/// Without that, everything else works, and a click on an app still brings back its shrunk window.
final class Windows {
    static let shared = Windows()

    /// `element` is missing for windows on other desktops, which macOS does not list. `frame` counts from the upper left corner.
    struct Item: Identifiable { var id: Int, title: String, isShrunk: Bool, isFront: Bool, element: AXUIElement?, process: pid_t = 0, frame: CGRect? = nil, isElsewhere = false }

    private(set) var shrunk: [DockWindow] = []
    private(set) var pictures: [Int: NSImage] = [:]
    private var elements: [Int: AXUIElement] = [:]
    private var observers: [pid_t: AXObserver] = [:], attempts: [pid_t: Int] = [:]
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
            let ask = OpenApps.identify(apps.map { ($0.bundleIdentifier, ($0.bundleURL ?? $0.executableURL)?.path(percentEncoded: false) ?? "", $0.processIdentifier) }).map { ($0.1, $0.0) }
            let found = await Self.find(ask)
            if Task.isCancelled { return }
            let new = found.map(\.0)
            let next = DockWindow.following(shrunk, now: new), added = new.filter { !shrunk.contains($0) }
            elements = Dictionary(found.map { ($0.0.id, $0.1.element) }) { first, _ in first }
            // Two windows are the same if only the title is different, so that is compared as well.
            guard next != shrunk || next.map(\.title) != shrunk.map(\.title) else { return }
            shrunk = next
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
        guard observers[process] == nil, attempts[process, default: 0] < 5 else { return }
        var observer: AXObserver?
        guard AXObserverCreate(process, { _, _, _, _ in MainActor.assumeIsolated { Windows.shared.update() } }, &observer) == .success, let observer else { return }
        let app = Self.application(process)
        for name in ["AXWindowMiniaturized", "AXWindowDeminiaturized", "AXUIElementDestroyed"] {
            // An app that is still starting doesn't answer yet, so it is asked again later. One that hangs is not asked forever.
            if AXObserverAddNotification(observer, app, name as CFString, nil) == .cannotComplete { attempts[process, default: 0] += 1; return }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        observers[process] = observer
    }

    func forget(_ process: pid_t) {
        attempts[process] = nil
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
        guard let element = item.element, let button = Self.value(element, "AXCloseButton") else { return }
        AXUIElementPerformAction(button as! AXUIElement, "AXPress" as CFString)
        update()
    }

    func shrink(_ item: Item) {
        guard let element = item.element else { return }
        AXUIElementSetAttributeValue(element, "AXMinimized" as CFString, item.isShrunk ? kCFBooleanFalse : kCFBooleanTrue)
        update()
    }

    func fillScreen(_ item: Item, of app: DockApp) {
        guard let element = item.element else { return }
        show(item, of: app)
        let isFull = Self.value(element, "AXFullScreen") as? Bool == true
        AXUIElementSetAttributeValue(element, "AXFullScreen" as CFString, isFull ? kCFBooleanFalse : kCFBooleanTrue)
    }

    /// `frame` counts from the upper left corner of the first screen, as macOS does for windows of other apps. Without a size the window only moves.
    func move(_ item: Item, to origin: CGPoint, size: CGSize? = nil, of app: DockApp) {
        guard let element = item.element else { return }
        show(item, of: app)
        func set(_ name: String, _ value: AXValue?) { if let value { AXUIElementSetAttributeValue(element, name as CFString, value) } }
        var origin = origin
        // The size once more at the end: on another screen the first one may have been cut.
        if var size { set("AXSize", AXValueCreate(.cgSize, &size)) }
        set("AXPosition", AXValueCreate(.cgPoint, &origin))
        if var size { set("AXSize", AXValueCreate(.cgSize, &size)) }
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

    /// All windows of an app, those on other desktops as well, with a picture of each if the user allows that.
    func all(of app: NSRunningApplication, largest: CGFloat) async -> [(Item, CGImage?)] {
        var items = list(of: app)
        guard Self.maySeePictures, let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else { return items.map { ($0, nil) } }
        let known = Set(items.map(\.id)), own = content.windows.filter { $0.owningApplication?.processID == app.processIdentifier && $0.windowLayer == 0 && $0.frame.width >= 100 && $0.frame.height >= 60 }
        for index in items.indices { items[index].frame = own.first { Int($0.windowID) == items[index].id }?.frame }
        for window in own where !known.contains(Int(window.windowID)) {
            guard let title = window.title, !title.isEmpty, window.isOnScreen ? !Self.isAllowed : OtherDesktops.has(window.windowID) else { continue }
            items.append(Item(id: Int(window.windowID), title: title, isShrunk: false, isFront: false, element: nil, process: app.processIdentifier, frame: window.frame, isElsewhere: !window.isOnScreen))
        }
        // At the same time, because each one takes a moment.
        let tasks = items.map { item in Task { await Self.image(of: item.id, in: content, largest: largest) } }
        var found: [(Item, CGImage?)] = []
        for (item, task) in zip(items, tasks) { found.append((item, await task.value)) }
        return found
    }

    func picture(of item: Item, largest: CGFloat) async -> CGImage? {
        guard item.id > 0, Self.maySeePictures, let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else { return nil }
        return await Self.image(of: item.id, in: content, largest: largest)
    }

    private static func picture(of id: Int, in content: SCShareableContent) async -> NSImage? {
        await image(of: id, in: content, largest: 512).map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
    }

    private static func image(of id: Int, in content: SCShareableContent, largest: CGFloat) async -> CGImage? {
        guard largest > 0 else { return nil }
        guard let source = content.windows.first(where: { Int($0.windowID) == id }), source.frame.width > 1 else { return nil }
        let options = SCStreamConfiguration()
        let scale = min(2, largest / max(source.frame.width, source.frame.height))
        options.width = Int(source.frame.width * scale)
        options.height = Int(source.frame.height * scale)
        options.showsCursor = false
        options.ignoreShadowsSingleWindow = true
        return try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: source), configuration: options)
    }

    // MARK: For the menu of an app

    func list(of app: NSRunningApplication) -> [Item] {
        guard Self.isAllowed else { return [] }
        let element = Self.application(app.processIdentifier)
        let front = Self.value(element, "AXMainWindow")
        return (Self.value(element, "AXWindows") as? [AXUIElement] ?? []).enumerated().compactMap { index, window in
            guard let title = Self.value(window, "AXTitle") as? String, !title.isEmpty, Self.value(window, "AXSubrole") as? String == "AXStandardWindow" else { return nil }
            var id: CGWindowID = 0
            if let number = Self.number { _ = number(window, &id) }
            // Without a number of its own it gets one that no window has, so that two of them are not taken for the same.
            return Item(id: id == 0 ? -1 - index : Int(id), title: title, isShrunk: Self.value(window, "AXMinimized") as? Bool == true, isFront: app.isActive && front.map { CFEqual($0, window) } == true, element: window)
        }
    }

    func show(_ item: Item, of app: DockApp) {
        guard let element = item.element else { return OtherDesktops.bring(item) }
        if item.isShrunk { AXUIElementSetAttributeValue(element, "AXMinimized" as CFString, kCFBooleanFalse) }
        raise(element, app)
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

/// Windows on other desktops. macOS has no public way to ask for them or to go there. If a later macOS takes these functions
/// away, such windows are simply not shown.
enum OtherDesktops {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Spaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias Process = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    private typealias Front = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UInt32, UInt32) -> CGError
    private typealias Post = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError

    private static let light = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static func function<T>(_ name: String, _ type: T.Type) -> T? { dlsym(light, name).map { unsafeBitCast($0, to: T.self) } }
    private static let connection = function("SLSMainConnectionID", Connection.self), spaces = function("SLSCopySpacesForWindows", Spaces.self)
    private static let front = function("_SLPSSetFrontProcessWithOptions", Front.self), post = function("SLPSPostEventRecordTo", Post.self)
    private static let process = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "GetProcessForPID").map { unsafeBitCast($0, to: Process.self) }

    /// Windows that are on no desktop at all are tabs behind others, or were never shown.
    static func has(_ window: UInt32) -> Bool {
        guard let connection, let spaces, front != nil, process != nil else { return false }
        let own = (spaces(connection(), 7, [window] as CFArray)?.takeRetainedValue() as? [NSNumber] ?? []).map(\.uint64Value)
        // Not visible although its desktop is: then the app has only put it away, and it is no window for the user.
        return !own.isEmpty && !Desktops.all.contains { $0.isShown && own.contains($0.id) }
    }

    /// Goes to the desktop of this window and puts it in front.
    static func bring(_ item: Windows.Item) {
        guard let front, let process else { return }
        var number = ProcessSerialNumber(), window = UInt32(item.id)
        guard process(item.process, &number) == noErr, front(&number, window, 0x200) == .success, let post else { return }
        // A click that hits nothing makes it the window that gets the keys.
        var bytes = [UInt8](repeating: 0, count: 0xf8)
        bytes[0x04] = 0xf8
        bytes[0x3a] = 0x10
        withUnsafeBytes(of: &window) { bytes.replaceSubrange(0x3c..<0x40, with: $0) }
        for index in 0x20..<0x30 { bytes[index] = 0xff }
        for kind: UInt8 in [1, 2] {
            bytes[0x08] = kind
            _ = post(&number, &bytes)
        }
    }
}
