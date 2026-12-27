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
    private var observers: [pid_t: AXObserver] = [:]
    /// Apps that gave no answer, and since when. They are asked again, less and less often.
    private var silent: [pid_t: Date] = [:]
    private var scan: Task<Void, Never>?, again: Task<Void, Never>?
    private typealias Number = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private nonisolated static let number = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow").map { unsafeBitCast($0, to: Number.self) }

    static var isAllowed: Bool { AXIsProcessTrusted() }
    static func ask() { AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }

    private nonisolated static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private nonisolated static func application(_ process: pid_t) -> AXUIElement {
        _ = patience
        return AXUIElementCreateApplication(process)
    }

    /// An app that hangs must not hold up the Dock. Set for this whole process, because every window has a time of its own otherwise.
    private nonisolated static let patience = AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25)

    // MARK: Shrunk windows

    /// Looks again soon. Many calls in a row lead to one look.
    func update() {
        guard Self.isAllowed else { return }
        scan?.cancel()
        again?.cancel()
        scan = Task {
            try? await Task.sleep(for: .milliseconds(120))
            if Task.isCancelled { return }
            let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
            let ask = OpenApps.identify(apps.map { ($0.bundleIdentifier, ($0.bundleURL ?? $0.executableURL)?.path(percentEncoded: false) ?? "", $0.processIdentifier) }).map { ($0.1, $0.0) }
            let answers = await Self.find(ask)
            if Task.isCancelled { return }
            // Only those that just answered, so this can't hold up the Dock.
            var isNew = false, quiet = Set(answers.filter { $0.windows == nil }.map(\.process))
            for answer in answers where answer.windows != nil && observers[answer.process] == nil {
                if observe(answer.process) { isNew = true } else { quiet.insert(answer.process) }
            }
            silent = Dictionary(uniqueKeysWithValues: quiet.map { ($0, silent[$0] ?? .now) })
            defer { if !Task.isCancelled { lookAgain(isNew) } }
            let found = answers.flatMap { $0.windows ?? [] }, new = Self.keeping(shrunk, of: Set(answers.filter { $0.windows == nil }.map(\.app)), beside: found.map(\.0))
            let next = DockWindow.following(shrunk, now: new), added = new.filter { !shrunk.contains($0) }
            elements = Dictionary(found.map { ($0.0.id, $0.1.element) } + new.compactMap { window in elements[window.id].map { (window.id, $0) } }) { first, _ in first }
            // Two windows are the same if only the title is different, so that is compared as well.
            guard next != shrunk || next.map(\.title) != shrunk.map(\.title) else { return }
            shrunk = next
            pictures = pictures.filter { elements[$0.key] != nil }
            NotificationCenter.default.post(name: .dockChanged, object: nil)
            if !added.isEmpty { await takePictures(added) }
        }
    }

    /// A window can have been shrunk just before its app was watched. And who gave no answer may have one later.
    private func lookAgain(_ isSoon: Bool) {
        guard isSoon || !silent.isEmpty else { return }
        let pause = isSoon ? 0 : silent.values.map { Self.pause(after: -$0.timeIntervalSinceNow) }.min() ?? 0
        again = Task {
            try? await Task.sleep(for: .seconds(pause))
            if !Task.isCancelled { update() }
        }
    }

    /// An app that is still starting answers soon. One that hangs is not asked all the time.
    static func pause(after waited: TimeInterval) -> TimeInterval { min(max(waited, 1), 60) }

    /// An app that is busy still has the windows it had. No answer doesn't mean that there are none.
    static func keeping(_ known: [DockWindow], of silent: Set<DockApp>, beside found: [DockWindow]) -> [DockWindow] {
        found + known.filter { silent.contains($0.app) && !found.contains($0) }
    }

    private nonisolated struct Found: @unchecked Sendable { var element: AXUIElement }
    /// No windows at all is an answer, nil is none.
    private nonisolated struct Answer: Sendable { var process: pid_t, app: DockApp, windows: [(DockWindow, Found)]? = nil }

    private nonisolated static func ask(_ element: AXUIElement, _ name: String) -> (value: CFTypeRef?, isSilent: Bool) {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return (result == .success ? value : nil, result == .cannotComplete)
    }

    @concurrent private nonisolated static func find(_ apps: [(pid_t, DockApp)]) async -> [Answer] {
        apps.map { process, app in
            let all = ask(application(process), "AXWindows")
            guard !all.isSilent else { return Answer(process: process, app: app) }
            var windows: [(DockWindow, Found)] = []
            for window in all.value as? [AXUIElement] ?? [] {
                let state = ask(window, "AXMinimized")
                // Each further question would wait as long again.
                if state.isSilent { return Answer(process: process, app: app) }
                var id: CGWindowID = 0
                guard state.value as? Bool == true, let number, number(window, &id) == .success else { continue }
                windows.append((DockWindow(app: app, id: Int(id), title: value(window, "AXTitle") as? String ?? ""), Found(element: window)))
            }
            return Answer(process: process, app: app, windows: windows)
        }
    }

    /// False if the app gave no answer.
    private func observe(_ process: pid_t) -> Bool {
        var observer: AXObserver?
        guard AXObserverCreate(process, { _, _, _, _ in MainActor.assumeIsolated { Windows.shared.update() } }, &observer) == .success, let observer else { return false }
        let app = Self.application(process)
        for name in ["AXWindowMiniaturized", "AXWindowDeminiaturized", "AXUIElementDestroyed"] {
            if AXObserverAddNotification(observer, app, name as CFString, nil) == .cannotComplete { return false }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        observers[process] = observer
        return true
    }

    func forget(_ process: pid_t) {
        silent[process] = nil
        putAway[process] = nil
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

    /// A click on the app in front puts its windows away, the next one brings the same ones back. False if there is nothing to do,
    /// then it is a click like any other. Windows in full screen stay, macOS cannot shrink them.
    func clickedAgain(_ app: NSRunningApplication) -> Bool {
        guard Self.isAllowed else { return false }
        let process = app.processIdentifier, isFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == process
        guard isFront || putAway[process] != nil else { return false }
        let items = list(of: app).filter { $0.element.map { Self.value($0, "AXFullScreen") as? Bool == true } != true }
        let (goes, comes) = Self.answer(items.map { ($0.id, $0.isShrunk) }, isFront: isFront, before: putAway[process] ?? [])
        putAway[process] = goes.isEmpty ? nil : goes
        // The one that was in front comes last, so it is in front again.
        for item in goes.isEmpty ? items.reversed() : items where goes.contains(item.id) || comes.contains(item.id) { shrink(item) }
        if !comes.isEmpty { app.activate(options: []) }
        return !goes.isEmpty || !comes.isEmpty
    }
    private var putAway: [pid_t: [Int]] = [:]

    static func answer(_ windows: [(id: Int, isShrunk: Bool)], isFront: Bool, before: [Int]) -> (goes: [Int], comes: [Int]) {
        let open = windows.filter { !$0.isShrunk }.map(\.id)
        if !open.isEmpty { return (isFront ? open : [], []) }
        return ([], windows.map(\.id).filter(before.contains))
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
    /// Neither permission is given, so no window was seen at all the last time.
    private(set) var isBlind = false

    /// With `screen` only the windows there.
    func all(of app: NSRunningApplication, largest: CGFloat, on screen: CGRect? = nil) async -> [(Item, CGImage?)] {
        var items = list(of: app)
        isBlind = !Self.isAllowed
        let content = Self.maySeePictures ? try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) : nil
        // Without pictures only the windows themselves can tell where they are.
        if screen != nil || content == nil { for index in items.indices { items[index].frame = items[index].element.flatMap(Self.frame) } }
        guard let content else { return Self.only(items, on: screen).map { ($0, nil) } }
        isBlind = false
        let known = Set(items.map(\.id)), own = content.windows.filter { $0.owningApplication?.processID == app.processIdentifier && $0.windowLayer == 0 && $0.frame.width >= 100 && $0.frame.height >= 60 }
        for index in items.indices { items[index].frame = own.first { Int($0.windowID) == items[index].id }?.frame ?? items[index].frame }
        for window in own where !known.contains(Int(window.windowID)) {
            guard let title = window.title, !title.isEmpty, window.isOnScreen ? !Self.isAllowed : OtherDesktops.has(window.windowID) else { continue }
            items.append(Item(id: Int(window.windowID), title: title, isShrunk: false, isFront: false, element: nil, process: app.processIdentifier, frame: window.frame, isElsewhere: !window.isOnScreen))
        }
        items = Self.only(items, on: screen)
        // At the same time, because each one takes a moment.
        let tasks = items.map { item in Task { await Self.image(of: item.id, in: content, largest: largest) } }
        var found: [(Item, CGImage?)] = []
        for (item, task) in zip(items, tasks) { found.append((item, await task.value)) }
        return found
    }

    private static func frame(_ window: AXUIElement) -> CGRect? {
        var origin = CGPoint.zero, size = CGSize.zero
        guard let place = value(window, "AXPosition"), let extent = value(window, "AXSize"),
              AXValueGetValue(place as! AXValue, .cgPoint, &origin), AXValueGetValue(extent as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private static func only(_ items: [Item], on screen: CGRect?) -> [Item] {
        guard let screen else { return items }
        let height = NSScreen.screens.first?.frame.maxY ?? 0
        let all = NSScreen.screens.map { CGRect(x: $0.frame.minX, y: height - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height) }
        // Shrunk windows are on no screen, so every Dock shows them.
        return items.filter { $0.isShrunk || stands($0.frame, on: screen, of: all) }
    }

    /// A window belongs to the screen that shows most of it. One that no screen shows must not get lost, so it is everywhere.
    static func stands(_ window: CGRect?, on screen: CGRect, of all: [CGRect]) -> Bool {
        guard let window else { return true }
        func part(_ screen: CGRect) -> CGFloat { let part = screen.intersection(window); return part.isNull ? 0 : part.width * part.height }
        guard let most = all.max(by: { part($0) < part($1) }), part(most) > 0 else { return true }
        return most == screen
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
