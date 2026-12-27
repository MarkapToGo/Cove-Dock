import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// What stands for this Dock at the top of the screen.
enum MenuIcon: String, CaseIterable {
    case face, color, dock, own, none

    /// Switched off has a setting of its own, from the time when there was only one icon.
    static var chosen: MenuIcon {
        get {
            guard Choices.isOn(Choices.menuIconKey) else { return .none }
            let choice = UserDefaults.standard.string(forKey: Choices.menuIconStyleKey).flatMap(MenuIcon.init) ?? .face
            return choice == .none || choice == .own && !hasOwn ? .face : choice
        }
        set {
            UserDefaults.standard.set(newValue != .none, forKey: Choices.menuIconKey)
            if newValue != .none { UserDefaults.standard.set(newValue.rawValue, forKey: Choices.menuIconStyleKey) }
            Choices.changed()
        }
    }

    var title: String {
        switch self {
        case .face: "Cove Dock"
        case .color: text("Cove Dock in color")
        case .dock: text("Dock")
        case .own: text("Own picture")
        case .none: text("None")
        }
    }

    var image: NSImage? {
        switch self {
        case .face: Self.drawing
        case .color: Self.small(NSApp.applicationIconImage)
        case .dock: NSImage(systemSymbolName: "dock.rectangle", accessibilityDescription: nil)
        case .own: NSImage(contentsOf: Self.file).flatMap(Self.small)
        case .none: nil
        }
    }

    private static let side: CGFloat = 18

    /// The one from the app icon, peeking up. In one color, which macOS adapts to the menu bar. Every line sits on whole pixels.
    static let drawing: NSImage = {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            guard let context = NSGraphicsContext.current else { return false }
            NSColor.black.set()
            let frame = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 1.5, width: 15, height: 15), xRadius: 4.5, yRadius: 4.5)
            frame.stroke()
            context.saveGraphicsState()
            frame.addClip()
            NSBezierPath(roundedRect: NSRect(x: 3, y: -6, width: 12, height: 16), xRadius: 3, yRadius: 3).fill()
            context.compositingOperation = .destinationOut
            for x: CGFloat in [6, 11] { NSBezierPath(rect: NSRect(x: x, y: 5, width: 1, height: 3)).fill() }
            let smile = NSBezierPath()
            smile.move(to: NSPoint(x: 7.5, y: 3.7))
            smile.curve(to: NSPoint(x: 10.5, y: 3.7), controlPoint1: NSPoint(x: 8.2, y: 3), controlPoint2: NSPoint(x: 9.8, y: 3))
            smile.lineCapStyle = .round
            smile.stroke()
            context.restoreGraphicsState()
            return true
        }
        image.isTemplate = true
        return image
    }()

    /// Icons have empty space around them, which would make them tiny up there.
    private static func small(_ image: NSImage?) -> NSImage? {
        guard let image, let look = IconShape.look(at: image) else { return nil }
        let part = look.part, whole = CGFloat(72)
        guard part.width > 0, part.height > 0, let map = IconShape.draw(Int(whole), { place in
            NSGraphicsContext.current?.imageInterpolation = .high
            let scale = (whole - 4) / max(part.width, part.height)
            image.draw(in: NSRect(x: place.midX - part.midX * scale, y: place.midY - part.midY * scale, width: 512 * scale, height: 512 * scale))
        }) else { return nil }
        let result = NSImage(size: NSSize(width: side, height: side))
        result.addRepresentation(map)
        map.size = result.size
        return result
    }

    // MARK: An own picture

    static var folder = URL.applicationSupportDirectory.appending(path: "Cove Dock", directoryHint: .isDirectory)
    private static var file: URL { folder.appending(path: "menu-bar.png") }

    static var hasOwn: Bool { FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) }

    static func take(_ picture: URL) throws {
        guard let data = OwnIcons.picture(from: picture) else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        chosen = .own
    }

    static func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .icns, .application]
        panel.message = text("Choose a picture, or another app to take its icon.")
        NSApp.activate()
        guard panel.runModal() == .OK, let picture = panel.url else { return }
        do { try take(picture) } catch { DockActions.alert(text("This could not be changed."), error.localizedDescription, [text("OK")]) }
    }
}

/// The choice in the settings.
struct MenuIconPicker: View {
    /// Only here so that a change draws this again.
    @AppStorage(Choices.menuIconKey) private var isShown = true
    @AppStorage(Choices.menuIconStyleKey) private var style = ""

    var body: some View {
        let chosen = isShown || !style.isEmpty ? MenuIcon.chosen : .none
        Picker(selection: Binding { chosen } set: { new in
            // Without a picture there is nothing to show yet.
            if new == .own, !MenuIcon.hasOwn { MenuIcon.choose() } else { MenuIcon.chosen = new }
        }) {
            ForEach(MenuIcon.allCases, id: \.self) { icon in
                Label { Text(icon.title) } icon: { if let image = icon.image { Image(nsImage: image) } }.tag(icon)
            }
        } label: {
            Text(text("Icon in the menu bar"))
            Text(text("Without it you get here by opening Cove Dock again, or with a right click on the dividing line in the Dock."))
        }
        if chosen == .own {
            LabeledContent(text("Own picture")) { Button(text("Choose …")) { MenuIcon.choose() } }
        }
    }
}
