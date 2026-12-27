import AppKit
import DockCore

/// Runs a piece of code when its menu entry is chosen. The entry keeps it alive.
private final class Action: NSObject {
    let run: () -> Void
    init(_ run: @escaping () -> Void) { self.run = run }
    @objc func act() { run() }
}

func actionItem(_ title: String, isOn: Bool = false, _ run: @escaping () -> Void) -> NSMenuItem {
    let action = Action(run)
    let item = NSMenuItem(title: title, action: #selector(Action.act), keyEquivalent: "")
    item.target = action
    item.representedObject = action
    item.state = isOn ? .on : .off
    return item
}

/// The right-click menu of one thing in the Dock, in Apple's order.
enum TileMenu {
    static func make(_ entry: DockEntry) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        switch entry {
        case .app(let app): fill(menu, app)
        case .folder(let path): fill(menu, folder: path)
        case .drive(let path):
            menu.addItem(actionItem(text("Open")) { OpenApps.shared.click(entry) })
            menu.addItem(actionItem(text("Eject")) { Drives.shared.eject(path) })
            menu.addItem(.separator())
            menu.addItem(actionItem(text("Hide This Drive")) { Drives.shared.hide(path) })
        case .window(let window):
            menu.addItem(actionItem(text("Open")) { Windows.shared.open(window) })
            menu.addItem(actionItem(text("Close")) { Windows.shared.close(window) })
        case .trash:
            menu.addItem(actionItem(text("Open")) { OpenApps.shared.click(entry) })
            menu.addItem(.separator())
            let empty = actionItem(text("Empty Trash …")) { DockActions.emptyTrash() }
            empty.isEnabled = TrashWatch.isFull
            menu.addItem(empty)
        case .separator: fillDock(menu)
        }
        return menu
    }

    private static func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: ""), menu = NSMenu()
        menu.autoenablesItems = false
        for item in items { menu.addItem(item) }
        item.submenu = menu
        return item
    }

    /// Takes the place of the one before it while Option is held.
    private static func option(_ item: NSMenuItem) -> NSMenuItem {
        item.isAlternate = true
        item.keyEquivalentModifierMask = .option
        return item
    }

    private static func fill(_ menu: NSMenu, _ app: DockApp) {
        let running = OpenApps.shared.running(app), isKept = Choices.kept.contains { $0.id == app.id }
        if let running {
            let windows = Windows.shared.list(of: running)
            for window in windows {
                let item = actionItem(window.title.count > 60 ? window.title.prefix(58) + " …" : window.title) { Windows.shared.show(window, of: app) }
                item.state = window.isFront ? .on : .off
                if window.isShrunk { item.image = NSImage(systemSymbolName: "diamond.fill", accessibilityDescription: text("In the Dock"))?.withSymbolConfiguration(.init(pointSize: 7, weight: .regular)) }
                menu.addItem(item)
            }
            if !windows.isEmpty { menu.addItem(.separator()) }
            let new = Windows.shared.newEntries(of: running)
            for entry in new { menu.addItem(actionItem(entry.title, entry.press)) }
            if !new.isEmpty { menu.addItem(.separator()) }
        }
        // Kept in the Dock or opened at login, such a program could not be started again.
        let isOnlyRunning = app.process != nil, desktops = isOnlyRunning ? [] : Desktops.entries(for: app)
        menu.addItem(submenu(text("Options"), (isOnlyRunning ? [] : [
            actionItem(text("Keep in Dock"), isOn: isKept) {
                if isKept { Choices.kept.removeAll { $0.id == app.id } } else { Choices.kept.append(app) }
            },
            actionItem(text("Open at Login"), isOn: LoginItems.shared.contains(app)) { LoginItems.shared.toggle(app) },
        ]) + [actionItem(text("Show in Cove")) { DockActions.reveal(.app(app)) }] + icons(app) + (desktops.isEmpty ? [] : [.separator()] + desktops)))
        menu.addItem(.separator())
        guard let running else { return menu.addItem(actionItem(text("Open")) { OpenApps.shared.click(.app(app)) }) }
        menu.addItem(actionItem(text("Show All Windows")) { DockActions.showWindows(of: running) })
        menu.addItem(running.isHidden ? actionItem(text("Show")) { running.unhide(); running.activate(options: []) } : actionItem(text("Hide")) { running.hide() })
        menu.addItem(option(actionItem(text("Hide Others")) { DockActions.hideOthers(app) }))
        menu.addItem(actionItem(text("Quit")) { running.terminate() })
        menu.addItem(option(actionItem(text("Force Quit")) { DockActions.forceQuit(running, OpenApps.shared.name(of: .app(app))) }))
    }

    private static func icons(_ app: DockApp) -> [NSMenuItem] {
        guard OwnIcons.isOn else { return [] }
        let change = actionItem(text("Change Icon …")) { OwnIcons.shared.choose(for: app) }
        return [.separator(), change] + (OwnIcons.shared.version(of: app) == nil ? [] : [actionItem(text("Original Icon")) { OwnIcons.shared.remove(for: app) }])
    }

    private static func fill(_ menu: NSMenu, folder path: String) {
        if OpenApps.isFolder(path) { fillView(menu, path) }
        menu.addItem(submenu(text("Options"), [
            actionItem(text("Remove from Dock")) { Choices.folders.removeAll { $0 == path } },
            actionItem(text("Show in Cove")) { DockActions.reveal(.folder(path)) },
        ]))
        menu.addItem(.separator())
        menu.addItem(actionItem(String(format: text("Open “%@”"), FileManager.default.displayName(atPath: path))) { OpenApps.shared.click(.folder(path)) })
    }

    /// How a folder looks in the Dock and when it opens.
    private static func fillView(_ menu: NSMenu, _ path: String) {
        menu.addItem(.sectionHeader(title: text("Sort by")))
        let order = Choices.order(of: path), view = Choices.view(of: path)
        let orders: [(Choices.FolderOrder, String)] = [(.name, text("Name")), (.added, text("Date Added")), (.modified, text("Date Modified")), (.created, text("Date Created")), (.kind, text("Kind"))]
        for (one, title) in orders { menu.addItem(actionItem(title, isOn: one == order) { Choices.set(one, for: path); FolderStacks.shared.reload(path) }) }
        menu.addItem(.sectionHeader(title: text("Display as")))
        let look = Choices.look(of: path), looks: [(Choices.FolderLook, String)] = [(.folder, text("Folder")), (.stack, text("Stack"))]
        for (one, title) in looks { menu.addItem(actionItem(title, isOn: one == look) { Choices.set(one, for: path); FolderStacks.shared.reload(path) }) }
        menu.addItem(.sectionHeader(title: text("View content as")))
        let views: [(Choices.FolderView, String)] = [(.fan, text("Fan")), (.grid, text("Grid")), (.list, text("List")), (.automatic, text("Automatic"))]
        for (one, title) in views { menu.addItem(actionItem(title, isOn: one == view) { Choices.set(one, for: path) }) }
        menu.addItem(.separator())
    }

    /// The menu on a dividing line, as in Apple's Dock. The one at the top of the screen has the same entries.
    static func fillDock(_ menu: NSMenu) {
        func toggle(_ on: String, _ off: String, _ key: String) -> NSMenuItem { actionItem(Choices.isOn(key) ? off : on) { Choices.toggle(key) } }
        menu.addItem(toggle(text("Turn Hiding On"), text("Turn Hiding Off"), Choices.hidesKey))
        menu.addItem(toggle(text("Turn Magnification On"), text("Turn Magnification Off"), Choices.growsKey))
        let sides: [(DockSide, String)] = [(.left, text("Left")), (.bottom, text("Bottom")), (.right, text("Right"))]
        menu.addItem(submenu(text("Position on Screen"), sides.map { side, title in actionItem(title, isOn: Choices.side == side) { Choices.side = side } }))
        menu.addItem(.separator())
        if let version = Updater.shared.ready { menu.addItem(actionItem(text("Restart to Update to %@", version)) { Updater.shared.restart() }) }
        menu.addItem(actionItem(text("Dock Settings …")) { SettingsWindow.shared.show() })
    }
}

/// The small menu at the top of the screen. This Dock has no menu bar of its own.
final class StatusMenu: NSObject, NSMenuDelegate {
    private(set) var item: NSStatusItem?

    /// Follows the settings.
    func show() {
        let icon = MenuIcon.chosen
        guard icon != .none else {
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
            return
        }
        defer { draw(icon) }
        guard item == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.item = item
    }

    /// A new own picture has the same name as the one before, so it is always read again.
    private func draw(_ icon: MenuIcon) {
        item?.button?.image = icon.image ?? MenuIcon.drawing
        item?.button?.setAccessibilityLabel(text("Dock of Cove"))
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        TileMenu.fillDock(menu)
        menu.addItem(actionItem(text("Hide Apple’s Dock"), isOn: AppleDockKeeper.isWanted) { AppleDockKeeper.isWanted.toggle() })
        menu.addItem(.separator())
        menu.addItem(actionItem(text("Quit")) { NSApp.terminate(nil) })
    }
}
