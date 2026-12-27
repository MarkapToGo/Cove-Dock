import AppKit
import Combine
import DockCore
import QuickLookThumbnailing
import SwiftUI

/// What is in a folder of the Dock, as a fan, a grid or a list above its icon.
final class FolderPanel {
    static let shared = FolderPanel()

    /// Counts what was asked for, so that a slow folder doesn't open after something else was clicked.
    private var wish = 0
    private var panel: NSPanel?, path: String?, dock: DockController?, monitors: [Any] = []

    func toggle(_ path: String, icon: NSRect, dock: DockController) {
        let isSame = self.path == path && self.dock === dock
        close()
        guard !isSame else { return }
        (self.path, self.dock) = (path, dock)
        let mine = wish
        Task {
            let files = await Self.read(path, Choices.order(of: path))
            guard mine == wish else { return }
            open(path, files, icon: icon, dock: dock)
        }
    }

    private func open(_ path: String, _ files: [URL], icon: NSRect, dock: DockController) {
        let chosen = Choices.view(of: path)
        // Apple decides the same way: a fan for a few things at the bottom, otherwise a grid.
        let view: Choices.FolderView = chosen == .automatic ? files.count <= 9 && dock.view.side == .bottom ? .fan : .grid : chosen == .fan && dock.view.side != .bottom ? .grid : chosen
        let screen = (NSScreen.screens.first { $0.frame.intersects(icon) } ?? NSScreen.screens[0]).visibleFrame.insetBy(dx: 8, dy: 0)
        let room = dock.view.side == .bottom ? screen.maxY - icon.maxY - 20 : screen.height - 16
        let content = FolderContent(folder: URL(filePath: path, directoryHint: .isDirectory), files: files, view: view, room: room) { [weak self] url in
            self?.close()
            if let url { OpenApps.shared.open(url) } else { OpenApps.shared.show(URL(filePath: path, directoryHint: .isDirectory)) }
        }
        let host = NSHostingView(rootView: content)
        let size = host.fittingSize
        let panel = KeyPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = view != .fan
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.contentView = host
        var place = switch dock.view.side {
        // The icons of a fan stand right above the icon of the folder, their names to the left.
        case .bottom: NSPoint(x: view == .fan ? icon.midX - size.width + 44 : icon.midX - size.width / 2, y: icon.maxY + 16)
        case .left: NSPoint(x: icon.maxX + 16, y: icon.midY - size.height / 2)
        case .right: NSPoint(x: icon.minX - 16 - size.width, y: icon.midY - size.height / 2)
        }
        place.x = min(max(place.x, screen.minX), screen.maxX - size.width)
        place.y = min(max(place.y, screen.minY), screen.maxY - size.height)
        panel.setFrameOrigin(place)
        panel.onCancel = { [weak self] in self?.close() }
        self.panel = panel
        self.path = path
        self.dock = dock
        dock.view.isHeld = true
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 1 }
        // A click anywhere else closes it. Clicks on the Dock do so by themselves.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { _ in MainActor.assumeIsolated { FolderPanel.shared.close() } }) { monitors.append(monitor) }
    }

    func close() {
        wish += 1
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
        dock?.view.isHeld = false
        panel?.close()
        (panel, path, dock) = (nil, nil, nil)
    }

    /// Hidden files stay out. Never more than 200, because a grid of thousands helps nobody.
    @concurrent nonisolated static func read(_ path: String, _ order: Choices.FolderOrder) async -> [URL] {
        let keys: [URLResourceKey] = [.addedToDirectoryDateKey, .contentModificationDateKey, .creationDateKey, .localizedTypeDescriptionKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: URL(filePath: path, directoryHint: .isDirectory), includingPropertiesForKeys: keys, options: .skipsHiddenFiles)) ?? []
        let known = files.map { ($0, try? $0.resourceValues(forKeys: Set(keys))) }
        func byName(_ one: URL, _ other: URL) -> Bool { one.lastPathComponent.localizedStandardCompare(other.lastPathComponent) == .orderedAscending }
        func byDate(_ date: (URLResourceValues) -> Date?) -> [URL] { known.sorted { ($0.1.flatMap(date) ?? .distantPast) > ($1.1.flatMap(date) ?? .distantPast) }.map(\.0) }
        let sorted: [URL] = switch order {
        case .name: files.sorted(by: byName)
        case .added: byDate(\.addedToDirectoryDate)
        case .modified: byDate(\.contentModificationDate)
        case .created: byDate(\.creationDate)
        case .kind: known.sorted { one, other in
            let (first, second) = (one.1?.localizedTypeDescription ?? "", other.1?.localizedTypeDescription ?? "")
            return first == second ? byName(one.0, other.0) : first < second
        }.map(\.0)
        }
        return Array(sorted.prefix(200))
    }
}

private final class KeyPanel: NSPanel {
    var onCancel: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel() }
}

struct FolderContent: View {
    let folder: URL, files: [URL], view: Choices.FolderView
    /// How high it may become on this screen.
    var room: CGFloat = 1000
    /// How many things of this height fit, beside what is always there.
    private func fits(_ height: CGFloat, beside other: CGFloat, atMost most: Int) -> Int { min(max(Int((room - other) / height), 1), most) }
    /// Nil opens the folder itself.
    let open: (URL?) -> Void

    var body: some View {
        switch view {
        case .fan: fan
        case .list: list.padding(8).frame(width: 300).glassEffect(.regular, in: .rect(cornerRadius: 18))
        case .grid, .automatic: grid.padding(18).glassEffect(.regular, in: .rect(cornerRadius: 26))
        }
    }

    private func icon(_ file: URL, _ size: CGFloat) -> some View { FilePicture(file: file, size: size) }

    private func button(_ file: URL, @ViewBuilder _ label: () -> some View) -> some View {
        Button { open(file) } label: { label().contentShape(.rect) }.buttonStyle(.plain).onDrag { NSItemProvider(object: file as NSURL) }.help(file.lastPathComponent)
    }

    private var openFolder: some View { Button { open(nil) } label: { Label(text("Open in Cove"), systemImage: "arrow.up.forward.app").contentShape(.rect) }.buttonStyle(.plain) }

    /// The first is at the bottom. The higher up, the further it leans to the right.
    private var fan: some View {
        let shown = Array(files.prefix(fits(58, beside: 50, atMost: 9)))
        func lean(_ step: Int) -> CGFloat { CGFloat(step * step) * 0.55 }
        return VStack(alignment: .trailing, spacing: 6) {
            openFolder.padding(.horizontal, 12).padding(.vertical, 6).glassEffect(.regular, in: .capsule).offset(x: lean(shown.count))
            ForEach(Array(shown.enumerated().reversed()), id: \.element) { step, file in
                button(file) {
                    HStack(spacing: 10) {
                        Text(file.lastPathComponent).lineLimit(1).truncationMode(.middle).padding(.horizontal, 10).padding(.vertical, 4).glassEffect(.regular, in: .capsule)
                        icon(file, 52).rotationEffect(.degrees(Double(step) * 0.9))
                    }
                }
                .offset(x: lean(step))
            }
        }
        .frame(maxWidth: 340, alignment: .trailing).padding(.trailing, 60).padding(.leading, 10).padding(.top, 12)
    }

    private var grid: some View {
        let columns = min(max(Int(Double(files.count).squareRoot().rounded(.up)), 3), 7)
        let rows = (files.count + columns - 1) / columns, most = fits(110, beside: 85, atMost: 5)
        return VStack(spacing: 12) {
            Text(FileManager.default.displayName(atPath: folder.path)).font(.headline)
            if files.isEmpty { Text(text("Empty")).foregroundStyle(.secondary).frame(width: 280, height: 60) } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(92), spacing: 8), count: columns), spacing: 14) {
                        ForEach(files, id: \.self) { file in
                            button(file) { VStack(spacing: 5) { icon(file, 60); Text(file.lastPathComponent).font(.system(size: 11.5)).lineLimit(2, reservesSpace: true).truncationMode(.middle).multilineTextAlignment(.center) }.frame(width: 92) }
                        }
                    }
                }
                .scrollIndicators(rows > most ? .automatic : .never).frame(width: CGFloat(columns) * 100 - 8, height: CGFloat(min(rows, most)) * 110 - 14)
            }
            openFolder
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 2) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(files, id: \.self) { file in
                        button(file) { HStack(spacing: 8) { icon(file, 18); Text(file.lastPathComponent).lineLimit(1).truncationMode(.middle); Spacer(minLength: 0) }.padding(.horizontal, 8).padding(.vertical, 4) }
                    }
                }
            }
            .frame(height: CGFloat(min(max(files.count, 1), fits(26, beside: 60, atMost: 18))) * 26)
            Divider()
            openFolder.padding(8)
        }
    }
}

/// The icon of a file, and as soon as there is one, a small picture of what is in it.
private struct FilePicture: View {
    let file: URL, size: CGFloat
    @StateObject private var preview = Preview()

    var body: some View {
        Group {
            if let picture = preview.picture { Image(nsImage: picture).resizable().scaledToFit().clipShape(.rect(cornerRadius: size * 0.05)).shadow(color: .black.opacity(0.3), radius: 1, y: 1) }
            else { Image(nsImage: NSWorkspace.shared.icon(forFile: file.path)).resizable() }
        }
        .frame(width: size, height: size)
        .task { await preview.load(file, size) }
    }

    private final class Preview: ObservableObject {
        @Published var picture: NSImage?

        func load(_ file: URL, _ size: CGFloat) async {
            let facts = try? file.resourceValues(forKeys: [.isDirectoryKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
            // Folders and apps have their icons. Files that are only in the cloud are not downloaded for a picture.
            guard size > 20, facts?.isDirectory != true, facts?.isUbiquitousItem != true || facts?.ubiquitousItemDownloadingStatus == .current else { return }
            let request = QLThumbnailGenerator.Request(fileAt: file, size: CGSize(width: size, height: size), scale: 2, representationTypes: .thumbnail)
            picture = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        }
    }
}
