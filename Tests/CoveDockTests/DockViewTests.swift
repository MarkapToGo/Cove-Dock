import AppKit
import DockCore
import Testing
@testable import CoveDock

@MainActor struct DockViewTests {
    private let entries: [DockEntry] = ["Music", "Calendar", "Notes", "Mail", "Maps"].map { .app(DockApp(id: "test.\($0)", path: "/System/Applications/\($0).app")) } + [.separator(1), .folder("/Applications"), .trash]

    private func make(grows: Bool = true) -> (DockView, NSWindow) {
        let frame = NSRect(x: 0, y: 0, width: 1200, height: 300)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = DockView(frame: frame, layout: DockLayout(tile: 70, largest: grows ? 112 : 70))
        window.contentView = view
        view.show(entries)
        view.isShown = true
        run(view, 1)
        return (view, window)
    }

    /// Lets time pass without waiting for it.
    private func run(_ view: DockView, _ seconds: Double) {
        let start = CACurrentMediaTime()
        for frame in 0..<Int(seconds * 60) { view.advance(by: 1 / 60, at: start + Double(frame) / 60) }
    }

    private func click(_ view: DockView, _ window: NSWindow, from: NSPoint, to: NSPoint, _ flags: NSEvent.ModifierFlags = []) {
        func event(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        view.mouseDown(with: event(.leftMouseDown, from))
        view.mouseUp(with: event(.leftMouseUp, to))
    }

    private func point(_ view: DockView, _ index: Int) -> NSPoint { NSPoint(x: view.bounds.midX + view.places[index].middle, y: 50) }

    @Test func growsUnderThePointerAndShrinksAgain() throws {
        let (view, window) = make()
        #expect(view.places.allSatisfy { $0.size == 70 })
        view.pointer = point(view, 2)
        run(view, 1)
        #expect(abs(view.places[2].size - 112) < 0.5)
        #expect(view.contains(NSPoint(x: point(view, 2).x, y: 115)), "a grown icon can be clicked at its top")
        if let folder = ProcessInfo.processInfo.environment["DOCK_PICTURE"] { try picture(window, folder) }
        view.pointer = nil
        run(view, 1)
        #expect(view.places.allSatisfy { $0.size == 70 })
        #expect(!view.contains(NSPoint(x: point(view, 2).x, y: 130)))
    }

    @Test func clicksOnlyWhereItWasPressed() {
        let (view, window) = make(grows: false)
        var clicked: [DockEntry] = []
        view.onClick = { clicked.append($0) }
        click(view, window, from: point(view, 1), to: point(view, 1))
        #expect(clicked == [entries[1]])
        click(view, window, from: point(view, 1), to: point(view, 3))
        click(view, window, from: point(view, 1), to: NSPoint(x: point(view, 1).x, y: 280))
        click(view, window, from: point(view, 5), to: point(view, 5))
        #expect(clicked.count == 1, "let go elsewhere, above the Dock, or on the line")
        click(view, window, from: point(view, 7), to: point(view, 7))
        #expect(clicked.last == .trash)
        #expect(!view.isBusy)
    }

    @Test func slidesAwayAndTellsWhenItIsGone() {
        let (view, _) = make()
        var isGone = false
        view.onHidden = { isGone = true }
        view.isShown = false
        run(view, 1)
        #expect(isGone)
        #expect(!view.contains(NSPoint(x: view.bounds.midX, y: 50)))
    }

    @Test func appsCanComeAndGoWhileThePointerIsThere() {
        let (view, _) = make()
        view.pointer = point(view, 4)
        run(view, 0.1)
        for count in [1, 0, 5, 3] {
            view.show(Array(entries.prefix(count)))
            run(view, 0.1)
            #expect(view.places.count == count)
        }
    }

    /// Glass only shows in a real window, so this one opens for a moment behind all others. Only runs when asked for.
    private func picture(_ window: NSWindow, _ folder: String) throws {
        window.backgroundColor = NSColor(red: 0.25, green: 0.42, blue: 0.48, alpha: 1)
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: .now + 0.6)
        let tool = Process()
        tool.executableURL = URL(filePath: "/usr/sbin/screencapture")
        tool.arguments = ["-x", "-o", "-l\(window.windowNumber)", folder + "/grown.png"]
        try tool.run()
        tool.waitUntilExit()
    }
}
