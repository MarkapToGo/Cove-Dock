import AppKit
import Combine
import DockCore
import SwiftUI

/// Live pictures of an app's windows above its icon. Apple's Dock has nothing like it, so it can be turned off.
final class Previews {
    static let shared = Previews()

    private var panel: NSPanel?, dock: DockController?, shown: DockEntry?, hovered: DockEntry?, clicked: DockEntry?
    private var opening: Task<Void, Never>?, watching: Task<Void, Never>?, peeking: Task<Void, Never>?
    private var peek: NSPanel?
    private var model: PreviewModel?

    /// Where a preview starts: above the icon, which moves with the pointer.
    func hover(_ entry: DockEntry?, icon: NSRect, dock: DockController) {
        opening?.cancel()
        hovered = entry
        if entry != clicked { clicked = nil }
        guard Choices.isOn(Choices.previewsKey), let entry, entry != clicked, case .app(let app) = entry else { return }
        opening = Task {
            // From one app to the next it is quick.
            try? await Task.sleep(for: .milliseconds(panel == nil ? 350 : 60))
            guard !Task.isCancelled, shown != entry else { return }
            guard let running = OpenApps.shared.running(app) else { return close() }
            let height = Choices.previewHeight, found = await Windows.shared.all(of: running, largest: height * 4)
            guard !Task.isCancelled, hovered == entry else { return }
            if found.isEmpty { close() } else { open(entry, app, running, found, icon, dock) }
        }
    }

    /// After a click it stays away until the pointer has been somewhere else.
    func dismiss(_ entry: DockEntry?) {
        clicked = entry
        opening?.cancel()
        close()
    }

    private func open(_ entry: DockEntry, _ app: DockApp, _ running: NSRunningApplication, _ found: [(Windows.Item, CGImage?)], _ icon: NSRect, _ dock: DockController) {
        watching?.cancel()
        endPeek()
        self.dock?.view.isHeld = false
        let area = (NSScreen.screens.first { $0.frame.intersects(icon) } ?? NSScreen.screens[0]).visibleFrame.insetBy(dx: 8, dy: 8)
        let model = PreviewModel(app: app, height: Choices.previewHeight, room: dock.view.side == .bottom ? area.width - 60 : area.width * 0.45)
        model.set(found)
        model.act = { [weak self] window, deed in self?.act(window, deed, entry, app) }
        model.onPoint = { [weak self] window in self?.point(at: window) }
        let host = PreviewHost(rootView: PreviewContent(model: model))
        host.onMove = { [weak model] in model?.move(to: $0) }
        host.onMiddleClick = { [weak model] in if let model, let window = model.windows.first(where: { $0.id == model.pointed }) { model.act(window, .close) } }
        let isNew = panel == nil, panel = panel ?? make()
        panel.contentView = host
        (self.panel, self.dock, self.model, shown) = (panel, dock, model, entry)
        dock.view.isHeld = true
        place(panel, host.fittingSize, icon, dock.view.side, area, moves: !isNew)
        if isNew {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            fadeIn(panel)
        }
        // Stays while the pointer is on the icon, on the way up, or on the pictures. Until then the pictures stay up to date.
        watching = Task {
            var misses = 0, rounds = 0, known = found.map(\.0.id)
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(150))
                misses = hovered == entry || panel.frame.insetBy(dx: -16, dy: -16).contains(NSEvent.mouseLocation) ? 0 : misses + 1
                if misses > 1 { break }
                rounds += 1
                guard rounds % 6 == 0 else { continue }
                let now = await Windows.shared.all(of: running, largest: model.height * 4)
                if Task.isCancelled { return }
                if now.isEmpty { break }
                model.set(now)
                if now.map(\.0.id) != known {
                    known = now.map(\.0.id)
                    host.layoutSubtreeIfNeeded()
                    place(panel, host.fittingSize, icon, dock.view.side, area, moves: true)
                }
            }
            if !Task.isCancelled { close() }
        }
    }

    private func fadeIn(_ panel: NSPanel) { NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 1 } }

    private func make() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.acceptsMouseMovedEvents = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        return panel
    }

    private func place(_ panel: NSPanel, _ size: NSSize, _ icon: NSRect, _ side: DockSide, _ area: NSRect, moves: Bool) {
        var place = switch side {
        case .bottom: NSPoint(x: icon.midX - size.width / 2, y: icon.maxY + 10)
        case .left: NSPoint(x: icon.maxX + 10, y: icon.midY - size.height / 2)
        case .right: NSPoint(x: icon.minX - 10 - size.width, y: icon.midY - size.height / 2)
        }
        place.x = max(min(place.x, area.maxX - size.width), area.minX).rounded()
        place.y = max(min(place.y, area.maxY - size.height), area.minY).rounded()
        let frame = NSRect(origin: place, size: size)
        guard moves, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return panel.setFrame(frame, display: true) }
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().setFrame(frame, display: true) }
    }

    private func act(_ window: Windows.Item, _ deed: PreviewModel.Deed, _ entry: DockEntry, _ app: DockApp) {
        endPeek()
        switch deed {
        case .show: dismiss(entry); Windows.shared.show(window, of: app)
        case .fill: dismiss(entry); Windows.shared.fillScreen(window, of: app)
        // The others stay visible, so that several windows can be closed one after the other.
        case .close: Windows.shared.close(window)
        case .shrink: Windows.shared.shrink(window)
        }
    }

    // MARK: The window in full size

    private func point(at window: Windows.Item?) {
        let isOpen = peek != nil
        peeking?.cancel()
        guard let window, let frame = window.frame, !window.isShrunk, Choices.isOn(Choices.peekKey) else { return endPeek() }
        peeking = Task {
            try? await Task.sleep(for: .milliseconds(isOpen ? 80 : 500))
            guard !Task.isCancelled, let picture = await Windows.shared.picture(of: window, largest: max(frame.width, frame.height) * 2), !Task.isCancelled, panel != nil else { return }
            endPeek()
            let top = NSScreen.screens[0].frame.maxY
            let peek = NSPanel(contentRect: NSRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            peek.isOpaque = false
            peek.backgroundColor = .clear
            peek.hidesOnDeactivate = false
            peek.isReleasedWhenClosed = false
            peek.ignoresMouseEvents = true
            peek.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
            peek.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            let view = NSView()
            view.wantsLayer = true
            view.layer?.contents = picture
            view.layer?.contentsGravity = .resize
            peek.contentView = view
            peek.alphaValue = 0
            peek.orderFrontRegardless()
            self.peek = peek
            fadeIn(peek)
        }
    }

    private func endPeek() {
        peeking?.cancel()
        peek?.close()
        peek = nil
    }

    private func close() {
        watching?.cancel()
        endPeek()
        guard let panel else { return }
        dock?.view.isHeld = false
        (self.panel, dock, model, shown) = (nil, nil, nil, nil)
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.1; panel.animator().alphaValue = 0 }, completionHandler: { MainActor.assumeIsolated { panel.close() } })
    }
}

/// Takes the first click, although its window is never in front. The middle button closes a window, as in a browser.
/// SwiftUI notices the pointer only in the app in front, which a Dock never is, so it is followed here.
private final class PreviewHost<Content: View>: NSHostingView<Content> {
    var onMiddleClick = {}, onMove: (CGPoint?) -> Void = { _ in }
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        self.area = area
    }

    private func tell(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        onMove(CGPoint(x: point.x, y: isFlipped ? point.y : bounds.height - point.y))
    }

    override func mouseMoved(with event: NSEvent) { super.mouseMoved(with: event); tell(event) }
    override func mouseEntered(with event: NSEvent) { super.mouseEntered(with: event); tell(event) }
    override func mouseExited(with event: NSEvent) { super.mouseExited(with: event); onMove(nil) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func otherMouseUp(with event: NSEvent) { if event.buttonNumber == 2 { onMiddleClick() } else { super.otherMouseUp(with: event) } }
}

final class PreviewModel: ObservableObject {
    enum Deed { case show, close, shrink, fill }

    let app: DockApp, height: CGFloat, room: CGFloat
    @Published private(set) var windows: [Windows.Item] = []
    @Published private(set) var pictures: [Int: CGImage] = [:]
    @Published private(set) var pointed: Int?
    var act: (Windows.Item, Deed) -> Void = { _, _ in }
    var onPoint: (Windows.Item?) -> Void = { _ in }

    init(app: DockApp, height: CGFloat, room: CGFloat) { (self.app, self.height, self.room) = (app, height, room) }

    func set(_ found: [(Windows.Item, CGImage?)]) {
        windows = found.map(\.0)
        // A shrunk window gives no new picture, so it keeps its last one.
        let known = pictures
        pictures = Dictionary(uniqueKeysWithValues: Set(windows.map(\.id)).compactMap { id in (found.first { $0.0.id == id }?.1 ?? known[id]).map { (id, $0) } })
    }

    /// Where each window is, from the upper left corner of the preview.
    var places: [Int: CGRect] = [:]

    func move(to point: CGPoint?) {
        let window = point.flatMap { point in windows.first { places[$0.id]?.contains(point) == true } }
        guard window?.id != pointed else { return }
        pointed = window?.id
        onPoint(window)
    }

    func size(of window: Windows.Item) -> CGSize {
        Rows.size(of: window.frame?.size ?? pictures[window.id].map { CGSize(width: $0.width, height: $0.height) }, height: height)
    }

    /// No more rows than fit on the screen.
    var rows: [[Windows.Item]] { Rows.fill(windows.map { size(of: $0).width + 12 }, gap: 6, room: room).prefix(3).map { $0.map { windows[$0] } } }
}

struct PreviewContent: View {
    @ObservedObject var model: PreviewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: model.app.path)).resizable().frame(width: 18, height: 18)
                Text(OpenApps.shared.name(of: .app(model.app))).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                if model.windows.count > 1 { Text("\(model.windows.count)").font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit() }
            }
            .padding(.leading, 6)
            VStack(spacing: 6) {
                ForEach(Array(model.rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 6) { ForEach(row) { window in PreviewItem(model: model, window: window, size: model.size(of: window)) } }
                }
            }
        }
        .padding(10)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .fixedSize()
    }
}

private struct PreviewItem: View {
    @ObservedObject var model: PreviewModel
    let window: Windows.Item, size: CGSize

    var body: some View {
        let isOver = model.pointed == window.id
        VStack(spacing: 5) {
            Group {
                if let picture = model.pictures[window.id] {
                    Image(decorative: picture, scale: 2).resizable().interpolation(.high).scaledToFit().clipShape(.rect(cornerRadius: 6))
                } else {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: model.app.path)).resizable().frame(width: 56, height: 56)
                }
            }
            .frame(width: size.width, height: size.height)
            .opacity(window.isShrunk ? 0.55 : 1)
            .overlay(alignment: .topLeading) { if isOver, window.element != nil { buttons.padding(6) } }
            HStack(spacing: 4) {
                if window.isShrunk { Image(systemName: "minus.circle").help(text("In the Dock")) }
                if window.isElsewhere { Image(systemName: "rectangle.on.rectangle").help(text("On another desktop")) }
                Text(window.title).lineLimit(1).truncationMode(.middle)
            }
            .font(.system(size: 11)).foregroundStyle(Color.primary.opacity(window.isFront || isOver ? 1 : 0.75)).frame(maxWidth: size.width)
        }
        .padding(6)
        .background(Color.primary.opacity(isOver ? 0.18 : 0), in: .rect(cornerRadius: 11))
        .contentShape(.rect)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.places[window.id] = $0 }
        .onTapGesture { model.act(window, .show) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.act(window, .show) }
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            button("xmark", Color(red: 1, green: 0.37, blue: 0.34), text("Close"), .close)
            button("minus", Color(red: 1, green: 0.74, blue: 0.18), window.isShrunk ? text("Show") : text("Minimize"), .shrink)
            button("arrow.up.left.and.arrow.down.right", Color(red: 0.16, green: 0.78, blue: 0.25), text("Full Screen"), .fill)
        }
        .padding(5)
        .background(.black.opacity(0.35), in: .capsule)
    }

    private func button(_ sign: String, _ color: Color, _ title: String, _ deed: PreviewModel.Deed) -> some View {
        Button { model.act(window, deed) } label: {
            Image(systemName: sign).font(.system(size: 7, weight: .bold)).foregroundStyle(.black.opacity(0.6)).frame(width: 14, height: 14).background(color, in: .circle).contentShape(.circle)
        }
        .buttonStyle(.plain).help(title).accessibilityLabel(title)
    }
}
