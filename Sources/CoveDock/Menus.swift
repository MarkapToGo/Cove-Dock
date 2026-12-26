import AppKit
import DockCore

/// Runs a piece of code when its menu entry is chosen. The entry keeps it alive.
private final class Action: NSObject {
    let run: () -> Void
    init(_ run: @escaping () -> Void) { self.run = run }
    @objc func act() { run() }
}

private func actionItem(_ title: String, isOn: Bool = false, _ run: @escaping () -> Void) -> NSMenuItem {
    let action = Action(run)
    let item = NSMenuItem(title: title, action: #selector(Action.act), keyEquivalent: "")
    item.target = action
    item.representedObject = action
    item.state = isOn ? .on : .off
    return item
}

/// The right-click menu of one icon.
enum TileMenu {
    static func make(_ entry: DockEntry) -> NSMenu {
        let menu = NSMenu()
        switch entry {
        case .app(let app):
            let running = OpenApps.shared.running(app)
            let isKept = Choices.kept.contains { $0.id == app.id }
            menu.addItem(actionItem(text("Keep in Dock"), isOn: isKept) {
                if isKept { Choices.kept.removeAll { $0.id == app.id } } else { Choices.kept.append(app) }
            })
            menu.addItem(actionItem(text("Show Its Folder")) { OpenApps.shared.show(URL(filePath: app.path).deletingLastPathComponent()) })
            menu.addItem(.separator())
            if let running {
                menu.addItem(running.isHidden ? actionItem(text("Show")) { running.unhide() } : actionItem(text("Hide")) { running.hide() })
                menu.addItem(actionItem(text("Quit")) { running.terminate() })
            } else {
                menu.addItem(actionItem(text("Open")) { OpenApps.shared.click(entry) })
            }
        case .folder, .trash: menu.addItem(actionItem(text("Open")) { OpenApps.shared.click(entry) })
        case .separator: break
        }
        return menu
    }
}

/// The small menu at the top of the screen. This Dock has no window of its own.
final class StatusMenu: NSObject, NSMenuDelegate {
    private var item: NSStatusItem?

    func show() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "dock.rectangle", accessibilityDescription: text("Dock of Cove"))
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.item = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(.sectionHeader(title: text("Dock of Cove (test version)")))
        menu.addItem(actionItem(text("Hide Automatically"), isOn: Choices.hides) { Choices.hides.toggle() })
        menu.addItem(actionItem(text("Icons Grow under the Pointer"), isOn: Choices.grows) { Choices.grows.toggle() })
        menu.addItem(actionItem(text("On Every Screen"), isOn: Choices.everyScreen) { Choices.everyScreen.toggle() })
        let sizes = NSMenu()
        for size in [40, 48, 56, 64, 70, 80, 96] { sizes.addItem(actionItem("\(size)", isOn: Int(Choices.tile) == size) { Choices.tile = CGFloat(size) }) }
        let size = NSMenuItem(title: text("Size"), action: nil, keyEquivalent: "")
        size.submenu = sizes
        menu.addItem(size)
        menu.addItem(.separator())
        menu.addItem(actionItem(text("Set Up Like Apple’s Dock")) { Choices.copyApple() })
        menu.addItem(actionItem(text("Quit")) { NSApp.terminate(nil) })
    }
}
