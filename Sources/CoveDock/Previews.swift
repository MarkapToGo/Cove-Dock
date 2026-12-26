import AppKit
import Combine
import DockCore
import SwiftUI

/// Small pictures of an app's windows above its icon. Apple's Dock has nothing like it, so it is off until the user turns it on.
final class Previews {
    static let shared = Previews()

    private var panel: NSPanel?, dock: DockController?, shown: DockEntry?, hovered: DockEntry?, clicked: DockEntry?
    private var opening: Task<Void, Never>?, watching: Task<Void, Never>?

    func hover(_ entry: DockEntry?, icon: NSRect, dock: DockController) {
        opening?.cancel()
        hovered = entry
        if entry != clicked { clicked = nil }
        guard Choices.isOn(Choices.previewsKey), let entry, entry != clicked, case .app(let app) = entry else { return }
        opening = Task {
            // From one app to the next it is quick, so that it does not flicker by.
            try? await Task.sleep(for: .milliseconds(panel == nil ? 500 : 80))
            guard !Task.isCancelled, shown != entry else { return }
            close()
            guard let running = OpenApps.shared.running(app) else { return }
            let windows = Windows.shared.list(of: running)
            if !windows.isEmpty { open(entry, app, windows, icon, dock) }
        }
    }

    /// After a click it stays away until the pointer has been somewhere else.
    func dismiss(_ entry: DockEntry?) {
        clicked = entry
        opening?.cancel()
        close()
    }

    private func open(_ entry: DockEntry, _ app: DockApp, _ windows: [Windows.Item], _ icon: NSRect, _ dock: DockController) {
        let pictures = WindowPictures()
        let content = PreviewContent(app: app, windows: Array(windows.prefix(6)), pictures: pictures, isUpright: dock.view.side != .bottom) { [weak self] window, closes in
            self?.dismiss(entry)
            if closes { Windows.shared.close(window) } else { Windows.shared.show(window, of: app) }
        }
        let host = EagerHost(rootView: content), size = host.fittingSize
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = host
        let screen = (NSScreen.screens.first { $0.frame.intersects(icon) } ?? NSScreen.screens[0]).frame.insetBy(dx: 8, dy: 8)
        var place = switch dock.view.side {
        case .bottom: NSPoint(x: icon.midX - size.width / 2, y: icon.maxY + 10)
        case .left: NSPoint(x: icon.maxX + 10, y: icon.midY - size.height / 2)
        case .right: NSPoint(x: icon.minX - 10 - size.width, y: icon.midY - size.height / 2)
        }
        place.x = max(min(place.x, screen.maxX - size.width), screen.minX)
        place.y = max(min(place.y, screen.maxY - size.height), screen.minY)
        panel.setFrameOrigin(place)
        panel.orderFrontRegardless()
        (self.panel, self.dock, shown) = (panel, dock, entry)
        dock.view.isHeld = true
        Task { for window in content.windows { if let picture = await Windows.shared.picture(of: window) { pictures.all[window.id] = picture } } }
        // Stays while the pointer is on the icon, on the way up, or on the pictures.
        watching = Task {
            var misses = 0
            while !Task.isCancelled, misses < 2 {
                try? await Task.sleep(for: .milliseconds(180))
                misses = hovered == entry || panel.frame.insetBy(dx: -14, dy: -14).contains(NSEvent.mouseLocation) ? 0 : misses + 1
            }
            if !Task.isCancelled { close() }
        }
    }

    private func close() {
        watching?.cancel()
        guard let panel else { return }
        dock?.view.isHeld = false
        panel.close()
        (self.panel, dock, shown) = (nil, nil, nil)
    }
}

/// Takes the first click, although its window is never in front.
private final class EagerHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class WindowPictures: ObservableObject { @Published var all: [Int: NSImage] = [:] }

struct PreviewContent: View {
    let app: DockApp, windows: [Windows.Item]
    @ObservedObject var pictures: WindowPictures
    let isUpright: Bool
    let choose: (Windows.Item, _ closes: Bool) -> Void

    var body: some View {
        let layout = isUpright ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        layout { ForEach(windows, id: \.id) { window in item(window) } }
            .padding(12).glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    private func item(_ window: Windows.Item) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text(window.title).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                Button { choose(window, true) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).contentShape(.rect) }.buttonStyle(.plain).help(text("Close"))
            }
            Button { choose(window, false) } label: {
                Group {
                    if let picture = pictures.all[window.id] { Image(nsImage: picture).resizable().scaledToFit().clipShape(.rect(cornerRadius: 6)) }
                    else { Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 64, height: 64) }
                }
                .frame(width: 190, height: 118).opacity(window.isShrunk ? 0.6 : 1).contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .frame(width: 190)
    }
}
