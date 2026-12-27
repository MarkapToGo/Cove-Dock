import AppKit
import CryptoKit
import DockCore
import SwiftUI
import UniformTypeIdentifiers

/// Icons the user chose for apps. Only this Dock shows them, the apps stay as they are.
final class OwnIcons {
    static let shared = OwnIcons()
    static var isOn: Bool { Choices.isOn(Choices.ownIconsKey) }

    /// Another folder is only for the tests.
    var folder: URL { didSet { names = nil } }
    /// Read once, because this is asked for every icon that is drawn. The number changes with every new choice.
    private var names: [String: Int]?
    private var count = 0

    init(folder: URL = .applicationSupportDirectory.appending(path: "Cove Dock/Icons", directoryHint: .isDirectory)) { self.folder = folder }

    private var known: [String: Int] {
        if let names { return names }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        let found = Dictionary(uniqueKeysWithValues: files.map { ($0, 0) })
        names = found
        return found
    }

    /// Java games all run as the same program, so each folder of a game counts as an app of its own.
    private func name(for app: DockApp) -> String {
        let words = app.process.map { app.path + "\n" + (GameIcons.shared.folder(of: $0) ?? "") } ?? app.id
        return SHA256.hash(data: Data(words.utf8)).map { String(format: "%02x", $0) }.joined() + ".png"
    }

    /// Tells whether and which one, without reading it.
    func version(of app: DockApp) -> Int? {
        guard Self.isOn, !known.isEmpty else { return nil }
        return known[name(for: app)]
    }

    func icon(of app: DockApp) -> NSImage? {
        guard version(of: app) != nil else { return nil }
        return NSImage(contentsOf: folder.appending(path: name(for: app)))
    }

    func set(_ file: URL, for app: DockApp) throws {
        guard let picture = Self.picture(from: file) else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = name(for: app)
        try picture.write(to: folder.appending(path: name), options: .atomic)
        count += 1
        names = known.merging([name: count]) { $1 }
        NotificationCenter.default.post(name: .dockChanged, object: nil)
    }

    /// Back to the icon of the app. What goes is only this Dock's small copy of the picture.
    func remove(for app: DockApp) {
        let name = name(for: app)
        try? FileManager.default.removeItem(at: folder.appending(path: name))
        names = known.filter { $0.key != name }
        NotificationCenter.default.post(name: .dockChanged, object: nil)
    }

    func choose(for app: DockApp) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .icns, .application]
        panel.message = text("Choose a picture, or another app to take its icon.")
        NSApp.activate()
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do { try set(file, for: app) } catch { DockActions.alert(text("This could not be changed."), error.localizedDescription, [text("OK")]) }
    }

    // MARK: Making it fit

    /// As large as Apple's icons: a picture without see-through parts gets their shape, one that would fill everything their size.
    static func picture(from file: URL) -> Data? {
        let isApp = (try? file.resourceValues(forKeys: [.contentTypeKey]))?.contentType?.conforms(to: .application) == true
        guard let image = isApp ? NSWorkspace.shared.icon(forFile: file.path(percentEncoded: false)) : NSImage(contentsOf: file), image.isValid else { return nil }
        // The largest one inside counts, not the first.
        let pixels = image.representations.map { NSSize(width: max($0.pixelsWide, Int($0.size.width)), height: max($0.pixelsHigh, Int($0.size.height))) }
        guard let size = pixels.max(by: { $0.width * $0.height < $1.width * $1.height }), size.width >= 1, size.height >= 1 else { return nil }
        guard let small = draw(32, { image.draw(in: $0) }) else { return nil }
        let all = 0..<32
        func shade(_ x: Int, _ y: Int) -> CGFloat { small.colorAt(x: x, y: y)?.alphaComponent ?? 0 }
        let isFull = all.allSatisfy { x in all.allSatisfy { shade(x, $0) > 0.98 } }
        let touches = all.contains { shade($0, 0) > 0.1 || shade($0, 31) > 0.1 || shade(0, $0) > 0.1 || shade(31, $0) > 0.1 }
        let tile = NSRect(x: 50, y: 50, width: 412, height: 412)
        return draw(512) { whole in
            NSGraphicsContext.current?.imageInterpolation = .high
            if isFull, let context = NSGraphicsContext.current?.cgContext {
                context.addPath(RoundedRectangle(cornerRadius: 94, style: .continuous).path(in: tile).cgPath)
                context.clip()
                image.draw(in: Self.place(size, in: tile, fills: true))
            } else {
                image.draw(in: Self.place(size, in: touches && !isApp && file.pathExtension.lowercased() != "icns" ? tile : whole, fills: false))
            }
        }?.representation(using: .png, properties: [:])
    }

    private static func place(_ size: NSSize, in area: NSRect, fills: Bool) -> NSRect {
        let x = area.width / size.width, y = area.height / size.height, scale = fills ? max(x, y) : min(x, y)
        return NSRect(x: area.midX - size.width * scale / 2, y: area.midY - size.height * scale / 2, width: size.width * scale, height: size.height * scale)
    }

    private static func draw(_ side: Int, _ body: (NSRect) -> Void) -> NSBitmapImageRep? {
        guard let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.retagging(with: .sRGB) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
        body(NSRect(x: 0, y: 0, width: side, height: side))
        return picture
    }
}

struct BetaMark: View {
    var body: some View {
        Text(text("Beta")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 7).padding(.vertical, 2).background(.quaternary, in: .capsule)
    }
}
