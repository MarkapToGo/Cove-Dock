import AppKit
import DockCore
import SwiftUI
import Testing
@testable import CoveDock

@MainActor struct DockViewTests {
    private let entries: [DockEntry] = ["Music", "Calendar", "Notes", "Mail", "Maps"].map { .app(DockApp(id: "test.\($0)", path: "/System/Applications/\($0).app")) } + [.separator(1), .folder("/Applications"), .trash]

    private func make(grows: Bool = true, side: DockSide = .bottom) -> (DockView, NSWindow) {
        let frame = side == .bottom ? NSRect(x: 0, y: 0, width: 1200, height: 300) : NSRect(x: 0, y: 0, width: 300, height: 1200)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = DockView(frame: frame, layout: DockLayout(tile: 70, largest: grows ? 112 : 70), side: side)
        view.isCalm = false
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
        view.onClick = { entry, _, _ in clicked.append(entry) }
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

    private func drag(_ view: DockView, _ window: NSWindow, _ points: [NSPoint]) {
        func event(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        view.mouseDown(with: event(.leftMouseDown, points[0]))
        for point in points.dropFirst() { view.mouseDragged(with: event(.leftMouseDragged, point)); run(view, 0.3) }
        view.mouseUp(with: event(.leftMouseUp, points.last!))
        run(view, 1)
    }

    @Test func iconsAreSortedAndRemovedByDragging() {
        let (view, window) = make(grows: false)
        var changes: [([DockEntry], Bool)] = [], clicks = 0
        view.onChange = { changes.append(($1, $2)) }
        view.onClick = { _, _, _ in clicks += 1 }
        drag(view, window, [point(view, 0), point(view, 1), NSPoint(x: point(view, 2).x + 10, y: 60)])
        #expect(changes.last?.0.prefix(3) == [entries[1], entries[2], entries[0]])
        #expect(changes.last?.1 == false)
        // An app never gets behind the dividing line, not even next to the Trash.
        drag(view, window, [point(view, 0), point(view, 7)])
        #expect(changes.last?.0.firstIndex(of: entries[1]) == 4)
        drag(view, window, [point(view, 2), NSPoint(x: point(view, 2).x, y: 270)])
        #expect(changes.last?.1 == true && view.places.count == entries.count - 1)
        // The Trash stays where it is.
        let count = changes.count
        drag(view, window, [point(view, 6), NSPoint(x: 600, y: 270)])
        #expect(changes.count == count && clicks == 0 && !view.isBusy)
    }

    @Test func standsUprightOnBothSides() throws {
        for side in [DockSide.left, .right] {
            let (view, window) = make(side: side)
            var clicked: [DockEntry] = []
            view.onClick = { entry, _, _ in clicked.append(entry) }
            // The first is at the top.
            func at(_ index: Int, away: CGFloat = 50) -> NSPoint { NSPoint(x: side == .left ? away : 300 - away, y: 600 - view.places[index].middle) }
            #expect(at(0).y > at(7).y)
            click(view, window, from: at(0), to: at(0))
            click(view, window, from: at(7), to: at(7))
            #expect(clicked == [entries[0], .trash])
            view.pointer = at(3)
            run(view, 1)
            #expect(abs(view.places[3].size - 112) < 0.5)
            if let folder = ProcessInfo.processInfo.environment["DOCK_PICTURE"], side == .left { try picture(window, folder, "left") }
            #expect(view.contains(at(3, away: 115)) && !view.contains(at(3, away: 160)))
        }
    }

    @Test func foldersOpenInTheirOrder() async throws {
        let files = FileManager.default, root = files.temporaryDirectory.appending(path: "CoveDockFolder-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: root.appending(path: "Reise"), withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        for (index, name) in ["Rechnung 10.pdf", "Rechnung 9.pdf", "Bild mit einem langen Namen.png", "Notizen.md", ".versteckt"].enumerated() {
            let file = root.appending(path: name)
            try Data("x".utf8).write(to: file)
            try files.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1e9 + Double(index) * 100)], ofItemAtPath: file.path)
        }
        let byName = await FolderPanel.read(root.path, .name).map(\.lastPathComponent)
        #expect(byName == ["Bild mit einem langen Namen.png", "Notizen.md", "Rechnung 9.pdf", "Rechnung 10.pdf", "Reise"])
        #expect(await FolderPanel.read(root.path, .modified).map(\.lastPathComponent).dropFirst().first == "Notizen.md")
        #expect(await FolderPanel.read(root.path + "/gone", .name).isEmpty)
        for view in [Choices.FolderView.fan, .grid, .list] {
            let host = NSHostingView(rootView: FolderContent(folder: root, files: await FolderPanel.read(root.path, .name), view: view) { _ in })
            let size = host.fittingSize
            #expect(size.width > 200 && size.width < 900 && size.height > 100 && size.height < 700, "\(view): \(size)")
            guard let folder = ProcessInfo.processInfo.environment["DOCK_PICTURE"] else { continue }
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            try picture(window, folder, view.rawValue)
        }
    }

    @Test func calendarShowsTheDate() throws {
        let icon = NSWorkspace.shared.icon(forFile: "/System/Applications/Calendar.app")
        func picture(_ day: Double) -> Data? { CalendarIcon.draw(on: icon, date: Date(timeIntervalSince1970: 1_798_286_400 + day * 86_400), locale: Locale(identifier: "de_DE")).tiffRepresentation }
        #expect(picture(0) != picture(1) && picture(0) == picture(0))
        guard let folder = ProcessInfo.processInfo.environment["DOCK_PICTURE"], let data = picture(0) else { return }
        try NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder + "/calendar.png"))
    }

    @Test func theHandsOfTheClockPointToTheTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        func turns(_ hour: Int, _ minute: Int, _ second: Int) throws -> [Double] {
            ClockIcon.turns(at: try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: hour, minute: minute, second: second))), in: calendar)
        }
        #expect(try turns(0, 0, 0) == [0, 0, 0] && turns(12, 0, 0) == [0, 0, 0])
        #expect(try turns(15, 0, 0) == [0.25, 0, 0] && turns(6, 30, 0) == [6.5 / 12, 0.5, 0])
        #expect(try turns(9, 0, 45) == [(9 + 0.75 / 60) / 12, 0.75 / 60, 0.75])
        // A full turn later it is the same picture, and the hands never point beyond 12.
        for hour in 0..<24 { #expect(try turns(hour, 59, 59).allSatisfy { $0 >= 0 && $0 < 1 }) }
    }

    @Test func theClockRunsOnlyWhileItIsSeen() async throws {
        let (view, window) = make()
        defer { view.stop(); window.contentView = nil }
        let clock = DockEntry.app(DockApp(id: ClockIcon.id, path: "/System/Applications/Clock.app"))
        let mail = DockEntry.app(DockApp(id: "com.apple.mail", path: "/System/Applications/Mail.app"))
        view.isCalm = true
        func shows(_ entries: [DockEntry]) async throws { view.show(entries); run(view, 1); try await Task.sleep(for: .milliseconds(500)) }
        view.isShown = true
        try await shows([mail])
        #expect(!view.isTicking, "no clock, nothing to do")
        try await shows([mail, clock])
        #expect(view.isTicking)
        let before = view.clockHands
        try await Task.sleep(for: .milliseconds(1200))
        #expect(before.count == 3 && view.clockHands != before, "it goes on by itself")
        view.isShown = false
        #expect(!view.isTicking)
        view.isShown = true
        #expect(view.isTicking)
        try await shows([mail])
        try await Task.sleep(for: .milliseconds(1100))
        #expect(!view.isTicking && view.clockHands.isEmpty, "gone with its icon")
        try await shows([clock])
        view.stop()
        #expect(!view.isTicking)
    }

    @Test func theClockHasAnEmptyFace() throws {
        let icon = NSWorkspace.shared.icon(forFile: "/System/Applications/Clock.app")
        for isDark in [false, true] {
            let face = try #require(ClockIcon.face(on: icon, isDark: isDark))
            let picture = NSBitmapImageRep(cgImage: try #require(face.cgImage(forProposedRect: nil, context: nil, hints: nil))), side = CGFloat(picture.pixelsWide)
            // In the middle, where the painted hands meet, there is only the sheet now.
            let middle = try #require(picture.colorAt(x: Int(side / 2), y: Int(side / 2))?.usingColorSpace(.sRGB))
            #expect(isDark ? middle.brightnessComponent < 0.3 : middle.brightnessComponent > 0.9)
            #expect(middle.saturationComponent < 0.1)
            #expect(picture.colorAt(x: 2, y: 2)?.alphaComponent == 0, "nothing outside of the icon")
            guard let folder = ProcessInfo.processInfo.environment["DOCK_PICTURE"] else { continue }
            let clock = ClockIcon.Hands(), layer = CALayer(), size = 256
            clock.isDark = isDark
            layer.frame = CGRect(x: 0, y: 0, width: size, height: size)
            layer.contents = face.cgImage(forProposedRect: nil, context: nil, hints: nil)
            layer.addSublayer(clock.layer)
            clock.place(in: layer.bounds.size)
            clock.show(Calendar.current.date(bySettingHour: 10, minute: 9, second: 30, of: .now)!)
            let context = try #require(CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            layer.render(in: context)
            try NSBitmapImageRep(cgImage: try #require(context.makeImage())).representation(using: .png, properties: [:])?.write(to: URL(filePath: folder + "/clock-\(isDark ? "dark" : "light").png"))
        }
    }

    @Test func namesCannotBreakOutOfAScript() {
        #expect(LoginItems.quoted("/A \"b\" \\ c.app") == "\"/A \\\"b\\\" \\\\ c.app\"")
    }

    @Test func menusHaveApplesEntries() {
        func titles(_ entry: DockEntry) -> [String] { TileMenu.make(entry).items.filter { !$0.isSeparatorItem }.map(\.title) }
        #expect(titles(entries[0]) == [text("Options"), text("Open")])
        #expect(titles(.trash) == [text("Open"), text("Empty Trash …")])
        #expect(TileMenu.make(.trash).items.last?.isEnabled == TrashWatch.isFull)
        #expect(titles(.separator(1)).count == 4)
        let folder = titles(.folder("/Applications"))
        #expect(folder.contains(text("Date Added")) && folder.contains(text("Fan")) && folder.contains(text("Stack")) && folder.contains(text("Options")))
        let options = TileMenu.make(entries[0]).items[0].submenu?.items.map(\.title)
        #expect(options?.prefix(3) == [text("Keep in Dock"), text("Open at Login"), text("Show in Cove")])
        // With one desktop there is nothing to assign to.
        #expect(options?.contains(text("Assign To")) == (Desktops.all.count > 1))
    }

    /// A preview is placed above the icon as large as it gets, not as large as it is when the pointer arrives.
    @Test func thePlaceForPreviewsIsAboveTheGrownIcon() throws {
        let (view, _) = make()
        view.grows = true
        var told = NSRect.zero
        view.onHover = { entry, icon in if entry != nil { told = icon } }
        view.pointer = point(view, 1)
        run(view, 1)
        let icons = (view.layer?.sublayers ?? []).flatMap { [$0] + ($0.sublayers ?? []) }.filter { $0.contents != nil }
        #expect(told.height > 0)
        #expect(icons.allSatisfy { $0.frame.height > told.height + 1 || $0.frame.maxY <= told.maxY + 1 })
    }

    /// Safari in Applications is a link. Its icon must not get the small arrow of links.
    @Test func aLinkedAppHasItsPlainIcon() throws {
        let files = FileManager.default, link = files.temporaryDirectory.appending(path: "CoveDockLink-\(UUID().uuidString).app").path(percentEncoded: false)
        try files.createSymbolicLink(atPath: link, withDestinationPath: "/System/Applications/Notes.app")
        defer { try? files.removeItem(atPath: link) }
        func picture(_ path: String) -> Data? { OpenApps.shared.icon(of: .app(DockApp(id: "a", path: path)))?.tiffRepresentation }
        #expect(picture(link) != nil && picture(link) == picture("/System/Applications/Notes.app"))
    }

    @Test func theKeyboardMovesThroughTheDock() throws {
        let (view, window) = make()
        var clicked: [DockEntry] = [], ended = 0
        view.onClick = { entry, _, _ in clicked.append(entry) }
        view.onKeysEnd = { ended += 1 }
        func press(_ code: Int, _ letters: String = "", _ time: Double = 0) throws {
            view.keyDown(with: try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: time, windowNumber: window.windowNumber, context: nil, characters: letters, charactersIgnoringModifiers: letters, isARepeat: false, keyCode: UInt16(code))))
            run(view, 0.5)
        }
        let all = entries.filter { !$0.isSeparator }
        // Right three times and left once, then Return.
        view.takeKeys()
        for code in [124, 124, 124, 123, 36] { try press(code) }
        #expect(clicked == [all[2]] && ended == 1 && !view.hasKeys)
        // From the first to the left comes the last.
        view.takeKeys()
        for code in [123, 36] { try press(code) }
        #expect(clicked.last == all.last)
        // Letters select by name, Escape ends without opening anything.
        let goal = try #require(all.dropFirst().first { !OpenApps.shared.name(of: $0).isEmpty }), name = OpenApps.shared.name(of: goal)
        let first = try #require(all.first { OpenApps.shared.name(of: $0).lowercased().hasPrefix(name.lowercased()) })
        view.takeKeys()
        for (index, letter) in name.enumerated() where letter.isLetter { try press(0, String(letter), 100 + Double(index) / 10) }
        try press(36)
        #expect(clicked.last == first)
        view.takeKeys()
        try press(53)
        #expect(clicked.count == 3 && ended == 4)
        // A right click takes the keys away as well, here next to the icons, where no menu opens.
        view.takeKeys()
        view.rightMouseDown(with: try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: 1, y: 40), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        #expect(!view.hasKeys && ended == 5)
    }

    /// The title of a shrunk window can change, for example with the next song. Its icon stays where it is and shows the new one.
    @Test func aShrunkWindowShowsItsNewTitle() throws {
        let (view, _) = make(), app = DockApp(id: "test.Music", path: "/System/Applications/Music.app")
        func shown(_ title: String) -> [DockEntry] { entries.dropLast() + [.window(DockWindow(app: app, id: 7, title: title)), .trash] }
        view.show(shown("First song"))
        run(view, 1)
        let index = try #require(view.tiles.firstIndex { if case .window = $0.entry { true } else { false } }), tile = view.tiles[index]
        view.pointer = point(view, index)
        run(view, 0.5)
        #expect(view.shownName == "First song")
        view.show(shown("Second song"))
        run(view, 0.1)
        #expect(view.shownName == "Second song" && view.tiles[index] === tile && view.tiles.count == entries.count + 1)
    }

    /// The selected icon has its name next to it, and is the largest one.
    @Test(arguments: [DockSide.bottom, .left, .right], [true, false]) func theSelectionCanBeSeen(side: DockSide, grows: Bool) throws {
        let (view, window) = make(grows: grows, side: side)
        view.grows = grows
        view.takeKeys()
        run(view, 0.5)
        for entry in entries where !entry.isSeparator {
            #expect(view.shownName == OpenApps.shared.name(of: entry))
            if grows { #expect(view.places.indices.max { view.places[$0].size < view.places[$1].size } == entries.firstIndex(of: entry)) }
            view.keyDown(with: try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48)))
            run(view, 0.5)
        }
        view.giveKeys()
        run(view, 0.5)
        #expect(view.shownName == nil)
    }

    @Test func theSelectionStaysWhenAnotherAppComesOrGoes() throws {
        let (view, window) = make()
        func press(_ code: UInt16, _ letters: String = "", _ keys: NSEvent.ModifierFlags = []) throws {
            view.keyDown(with: try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: keys, timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: letters, charactersIgnoringModifiers: letters, isARepeat: false, keyCode: code)))
            run(view, 0.6)
        }
        view.takeKeys()
        for _ in 0..<3 { try press(124) }
        let name = OpenApps.shared.name(of: entries[3])
        #expect(view.shownName == name)
        // Two in front of it go, and it moves with them.
        view.show(Array(entries.dropFirst(2)))
        run(view, 1)
        #expect(view.shownName == name)
        view.show(entries)
        run(view, 1)
        #expect(view.shownName == name)
        // Shortcuts are no letters, and the selected app itself ends.
        try press(46, "m", .command)
        #expect(view.shownName == name)
        view.show(entries.filter { $0 != entries[3] })
        run(view, 1)
        #expect(view.shownName == OpenApps.shared.name(of: entries[0]))
        view.giveKeys()
    }

    /// Apps go to the apps, files and folders behind the line. Elsewhere nothing makes room.
    @Test func thingsFromElsewhereFindTheirPlace() throws {
        let (view, window) = make(), board = NSPasteboard(name: .init("CoveDockTest.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        var changed: [DockEntry] = []
        view.onChange = { moved, _, _ in changed.append(moved) }
        func hold(_ path: String, _ index: Int, _ part: Double) -> NSDragOperation {
            board.clearContents()
            board.writeObjects([URL(filePath: path) as NSURL])
            let place = view.places[index]
            defer { run(view, 0.6) }
            return view.draggingUpdated(Drag(board, window, NSPoint(x: view.bounds.midX + place.start + place.length * part, y: 50)))
        }
        // A file between two apps: over an app it would open there, but no place is made.
        #expect(hold("/etc/hosts", 1, 0.02) != [] && view.tiles.count == entries.count)
        view.draggingExited(nil)
        // Between the folder and the Trash it is taken in.
        #expect(hold("/etc/hosts", 6, 0.02) != [] && view.tiles.count == entries.count + 1)
        #expect(view.performDragOperation(Drag(board, window, .zero)))
        #expect(changed == [.folder("/etc/hosts")] || changed == [.folder("/private/etc/hosts")])
        view.show(entries)
        run(view, 1)
        // Near the edge of the Trash it is meant for the Trash, which stays where it is.
        for part in [0.12, 0.5, 0.88] { #expect(hold("/etc/hosts", 7, part) != [] && view.tiles.count == entries.count) }
        view.draggingExited(nil)
        // "Delete" would ask the source to delete as well. So it is only said if the source allows nothing else.
        for (mask, wanted) in [([.copy, .move, .generic, .delete], .generic), ([.move, .delete], .move), (.delete, .delete)] as [(NSDragOperation, NSDragOperation)] {
            let drag = Drag(board, window, NSPoint(x: view.bounds.midX + view.places[7].start + view.places[7].length / 2, y: 50))
            drag.draggingSourceOperationMask = mask
            #expect(view.draggingUpdated(drag) == wanted)
            view.draggingExited(nil)
        }
        // An app behind the line stays outside, in front of it there is room.
        let app = "/System/Applications/Chess.app"
        _ = hold(app, 6, 0.02)
        #expect(view.tiles.count == entries.count)
        #expect(hold(app, 2, 0.02) != [] && view.tiles.count == entries.count + 1)
        view.draggingExited(nil)
        run(view, 1)
        #expect(view.tiles.count == entries.count && !view.isBusy)
    }

    /// The icons are already as large as the screen allows, so pulling further changes nothing.
    @Test func theLineNeverPullsPastTheScreen() throws {
        let before = Choices.tile
        defer { Choices.tile = before }
        let frame = NSRect(x: 0, y: 0, width: 900, height: 300), window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        Choices.tile = 128
        let view = DockView(frame: frame, layout: Choices.layout)
        view.isCalm = false
        window.contentView = view
        view.show(entries)
        view.isShown = true
        run(view, 1)
        let line = try #require(view.places.indices.first { view.tiles[$0].entry.isSeparator }), x = view.bounds.midX + view.places[line].middle
        func event(_ kind: NSEvent.EventType, _ y: Double) throws -> NSEvent { try #require(NSEvent.mouseEvent(with: kind, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)) }
        let size = view.places[0].size
        #expect(size < 128)
        view.mouseDown(with: try event(.leftMouseDown, 40))
        view.mouseDragged(with: try event(.leftMouseDragged, 90))
        #expect(Choices.tile == size, "not larger than what fits")
        view.mouseDragged(with: try event(.leftMouseDragged, 30))
        #expect(Choices.tile == size - 10, "and smaller at once")
        view.mouseUp(with: try event(.leftMouseUp, 30))
    }

    /// DOCK_SEEDS=<first>-<last> tries other orders than usual.
    private nonisolated static let seeds: ClosedRange<Int> = {
        let ends = ProcessInfo.processInfo.environment["DOCK_SEEDS"]?.split(separator: "-").compactMap { Int($0) } ?? []
        return ends.count == 2 && ends[0] <= ends[1] ? ends[0]...ends[1] : 1...12
    }()

    /// Random things in a random order. Whatever happens, the Dock ends up showing what it should, with nothing left over.
    @Test(arguments: seeds) func survivesAnything(seed: Int) throws {
        var random = Numbers(state: UInt64(seed) &* 0x9E37_79B9_7F4A_7C15)
        let kept = Choices.tile
        defer { Choices.tile = kept }
        let side = DockSide.allCases[seed % 3], (view, window) = make(grows: seed % 2 == 0, side: side), board = NSPasteboard(name: .init("CoveDockTest.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        // Menus wait for an answer, so nothing here holds an icon long enough for one.
        let all = entries, more: [DockEntry] = ["Chess", "Books", "Clock", "Stocks"].map { .app(DockApp(id: $0 == "Clock" ? ClockIcon.id : "test.\($0)", path: "/System/Applications/\($0).app")) } + [.folder("/usr"), .drive("/"), .drive("/Volumes"), .folder("/etc/hosts"), .folder("/not/there")]
        var now = all
        view.onChange = { _, new, _ in now = new }
        func point() -> NSPoint { NSPoint(x: .random(in: -20...view.bounds.width + 20, using: &random), y: .random(in: -20...view.bounds.height + 20, using: &random)) }
        func onDock() -> NSPoint {
            let along = view.places.randomElement(using: &random).map { $0.middle } ?? 0
            return switch side { case .bottom: NSPoint(x: view.bounds.midX + along, y: 40); case .left: NSPoint(x: 40, y: view.bounds.midY - along); case .right: NSPoint(x: view.bounds.width - 40, y: view.bounds.midY - along) }
        }
        func mouse(_ kind: NSEvent.EventType, _ point: NSPoint) throws -> NSEvent { try #require(NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)) }
        for _ in 0..<250 {
            switch Int.random(in: 0..<11, using: &random) {
            case 0:
                let apps = (all + more).filter { $0.app != nil }.shuffled(using: &random).prefix(.random(in: 0...9, using: &random)), folders = (all + more).filter { if case .folder = $0 { true } else { false } }.shuffled(using: &random).prefix(.random(in: 0...4, using: &random))
                // Shrunk windows, some of them with another title than the last time.
                let windows = (1...4).shuffled(using: &random).prefix(.random(in: 0...3, using: &random)).map { DockEntry.window(DockWindow(app: DockApp(id: "test.Music", path: "/System/Applications/Music.app"), id: $0, title: "Title \(Int.random(in: 0...3, using: &random))")) }
                now = apps + (apps.isEmpty ? [] : [.separator(1)]) + folders + windows + [.trash]
                view.show(now)
            case 1, 2: view.pointer = Bool.random(using: &random) ? onDock() : Bool.random(using: &random) ? point() : nil
            case 3: view.isShown.toggle()
            case 4, 5:
                view.mouseDown(with: try mouse(.leftMouseDown, onDock()))
                for _ in 0..<Int.random(in: 0...3, using: &random) { view.mouseDragged(with: try mouse(.leftMouseDragged, Bool.random(using: &random) ? onDock() : point())); run(view, 0.05) }
                if Bool.random(using: &random) { view.show(now) }
                view.mouseUp(with: try mouse(.leftMouseUp, point()))
            case 6: view.takeKeys()
            case 7: for code in [123, 124, 125, 126, 48, 115, 119, 53].shuffled(using: &random).prefix(3) where code == 48 || code == 53 || code > 100 {
                // Across the Dock, the arrows open a menu.
                if side == .bottom ? [125, 126].contains(code) : [123, 124].contains(code) { continue }
                if view.hasKeys { view.keyDown(with: try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code)))) }
            }
            case 8:
                board.clearContents()
                board.writeObjects([URL(filePath: ["/etc/hosts", "/System/Applications/Maps.app", "/System/Applications/Chess.app", "/usr"].randomElement(using: &random)!) as NSURL])
                for _ in 0..<Int.random(in: 1...4, using: &random) { _ = view.draggingUpdated(Drag(board, window, onDock())); run(view, 0.05) }
                if Bool.random(using: &random) { view.show(now) }
                view.draggingExited(nil)
            case 9: view.apply(DockLayout(tile: .random(in: 16...128, using: &random).rounded(), largest: .random(in: 16...128, using: &random).rounded()), side: side)
            default: view.grows.toggle()
            }
            run(view, .random(in: 0...0.4, using: &random))
            #expect(view.places.allSatisfy { $0.start.isFinite && $0.length.isFinite && $0.length >= 0 && $0.size >= 0 })
        }
        view.giveKeys()
        view.pointer = nil
        view.isShown = true
        view.show(now)
        run(view, 2)
        #expect(view.tiles.map(\.entry) == now && !view.isBusy)
        func titles(_ entries: [DockEntry]) -> [String] { entries.compactMap { if case .window(let window) = $0 { window.title } else { nil } } }
        #expect(titles(view.tiles.map(\.entry)) == titles(now))
        #expect(view.icons.layer?.sublayers?.count == now.count * 4, "every icon has four layers, and none is left of the others")
        #expect(view.tiles.allSatisfy { $0.presence == 1 && $0.offset == 0 && $0.icon.frame.width > 0 })
        #expect(view.shownName == nil)
    }

    @Test func theKeyboardOpensAFileInAFolder() throws {
        let files = ["Alpha", "Beta", "Gamma", "Delta", "Echo"].map { URL(filePath: "/tmp/\($0).txt") }, keys = FolderKeys()
        var opened: [URL?] = []
        let content = FolderContent(folder: URL(filePath: "/tmp"), files: files, view: .grid, keys: keys) { opened.append($0) }
        func press(_ code: UInt16, _ letters: String = "") throws -> Bool { keys.press(try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: letters, charactersIgnoringModifiers: letters, isARepeat: false, keyCode: code)), content) }
        #expect(try !press(36, "\r"), "nothing is selected yet")
        for code: UInt16 in [125, 124, 125] { #expect(try press(code)) }
        #expect(keys.selected == 4)
        #expect(try press(5, "g") && keys.selected == 2 && press(36, "\r"))
        #expect(opened == [files[2]])
        #expect(OpenApps.shared.displayName("/System/Applications/TextEdit.app").hasSuffix(".app") == false && OpenApps.shared.displayName("/tmp/Alpha.txt") == "Alpha.txt")
        #expect(try !press(53), "Escape closes the folder")
    }

    @Test func foldersAndPreviewsStayOnSmallScreens() {
        let files = (0..<60).map { URL(filePath: "/tmp/File \($0).txt") }
        for room in [350.0, 500, 620, 900, 1300] {
            for view in [Choices.FolderView.fan, .grid, .list] {
                let size = NSHostingView(rootView: FolderContent(folder: URL(filePath: "/tmp"), files: files, view: view, room: room) { _ in }).fittingSize
                #expect(size.height <= room && size.height > 150, "\(view) \(room) \(size)")
            }
            for height in [0.0, 100, 130, 180] {
                let model = PreviewModel(app: DockApp(id: "x", path: "/System/Applications/Mail.app"), height: height, room: 700, tall: room)
                model.set((1...12).map { (Windows.Item(id: $0, title: "Window \($0)", isShrunk: false, isFront: false, element: nil, frame: CGRect(x: 0, y: 0, width: 1200, height: 800)), nil) })
                let size = NSHostingView(rootView: PreviewContent(model: model)).fittingSize
                #expect(size.height <= room && size.width <= 760, "\(height) \(room) \(size)")
            }
        }
    }

    @Test func aDownloadFillsTheBarOfItsFolder() {
        let path = "/CoveDockProgress", one = UUID(), other = UUID(), progress = FolderProgress.shared
        progress.follow([path])
        defer { progress.follow([]) }
        #expect(progress.value(of: path) == nil)
        progress.set(path, one, 0.5)
        progress.set(path, other, 0.1)
        #expect(abs((progress.value(of: path) ?? 0) - 0.3) < 0.001)
        progress.set(path, one, nil)
        progress.set(path, other, nil)
        #expect(progress.value(of: path) == nil)
        // The last step arrives after the end.
        progress.set(path, one, 0.99)
        #expect(progress.value(of: path) == nil)
        // The end arrives before the first step, and something for a folder that is no longer in the Dock.
        let late = UUID()
        progress.set(path, late, nil)
        progress.set(path, late, 0.9)
        progress.set("/CoveDockOther", one, 0.4)
        #expect(progress.value(of: path) == nil && progress.value(of: "/CoveDockOther") == nil)
    }

    @Test func desktopsAreReadWithoutFullScreenApps() {
        let screens: [[String: Any]] = [["Display Identifier": "A", "Current Space": ["id64": 1], "Spaces": [["id64": 1, "uuid": "", "type": 0], ["id64": 5, "uuid": "x", "type": 4], ["id64": 7, "uuid": "y", "type": 0]]]]
        #expect(Desktops.read(screens) == [.init(id: 1, name: "", screen: "A", isShown: true), .init(id: 7, name: "y", screen: "A", isShown: false)])
        #expect(Desktops.read([[:]]).isEmpty)
    }

    /// The first file covers most of the stack, the others show above it.
    /// Free height and width above the Dock: a small MacBook, a normal screen, a portrait one and a 6K one.
    @Test(arguments: [(1024.0, 560.0), (1440, 780), (1080, 1800), (6016, 3200), (800, 420)]) func previewsAndFoldersFitOnEveryScreen(width: Double, height: Double) {
        var random = Numbers(state: 77)
        for count in [1, 2, 5, 9, 17, 60] {
            for picture in [0.0, 80, 130, 240] {
                let model = PreviewModel(app: DockApp(id: "a", path: "/"), height: picture, room: width - 60, tall: height)
                model.set((1...count).map { (Windows.Item(id: $0, title: String(repeating: "Window ", count: .random(in: 1...30, using: &random)), isShrunk: false, isFront: false, element: nil, frame: CGRect(x: 0, y: 0, width: .random(in: 40...5000, using: &random), height: .random(in: 30...3000, using: &random))), nil) })
                let size = NSHostingView(rootView: PreviewContent(model: model)).fittingSize
                #expect(size.width <= width && size.height <= height, "\(count) windows, pictures \(picture): \(size)")
            }
            for view in [Choices.FolderView.fan, .grid, .list] {
                let files = (0..<count).map { URL(filePath: "/tmp/" + String(repeating: "long name ", count: $0 % 12 + 1) + "\($0).txt") }
                let size = NSHostingView(rootView: FolderContent(folder: URL(filePath: "/tmp"), files: files, view: view, room: height) { _ in }).fittingSize
                #expect(size.width <= width && size.height <= height, "\(count) files, \(view): \(size)")
            }
        }
    }

    @Test(arguments: DockSide.allCases) func aBadgeSitsOnTheIconAndAnAppThatAsksJumpsThreeTimes(side: DockSide) throws {
        let (view, _) = make(side: side), signals = Signals.shared
        defer { signals.take([:], []) }
        let tile = view.tiles[2], rest = tile.icon.frame
        for number in ["3", "128", "1.234.567"] {
            signals.take(["test.Notes": number], [])
            view.show(entries)
            run(view, 0.1)
            #expect(!tile.badge.isHidden && tile.number.string as? String == number)
            #expect(tile.badge.frame.intersects(tile.icon.frame) && abs(tile.badge.frame.maxX - tile.icon.frame.maxX) < 3, "\(tile.badge.frame) on \(tile.icon.frame)")
            #expect(tile.number.preferredFrameSize().width <= tile.badge.frame.width, "\(number) fits into its badge")
            let others = view.tiles.filter { $0 !== tile && !$0.badge.isHidden }
            #expect(others.isEmpty)
        }
        // Three jumps of 0.7 seconds, away from the edge of the screen, then it stands still again.
        signals.take([:], ["test.Notes"])
        view.show(entries)
        #expect(tile.badge.isHidden)
        let start = CACurrentMediaTime()
        var highest: CGFloat = 0, landings = 0, wasUp = false
        for frame in 0..<180 {
            view.advance(by: 1 / 60, at: start + Double(frame) / 60)
            let now = tile.icon.frame, up = switch side { case .bottom: now.minY - rest.minY; case .left: now.minX - rest.minX; case .right: rest.minX - now.minX }
            highest = max(highest, up)
            if up > 10 { wasUp = true } else if wasUp, up < 6 { landings += 1; wasUp = false }
        }
        #expect(landings == 3 && highest > 30 && highest <= 36, "\(landings) jumps, \(highest) high")
        #expect(tile.icon.frame == rest)
        // It still asks, but doesn't start over with every picture.
        view.show(entries)
        run(view, 0.35)
        #expect(tile.icon.frame == rest)
    }

    @Test func theIconOfAnEndedProgramIsForgotten() throws {
        let apps = OpenApps.shared, entry = DockEntry.app(DockApp(process: 999_999, path: "/usr/bin/true"))
        let first = try #require(apps.picture(of: entry, size: 64))
        #expect(apps.picture(of: entry, size: 64) === first, "kept as long as it runs")
        // Its windows in the Dock show the same icon.
        let window = DockEntry.window(DockWindow(app: DockApp(process: 999_999, path: "/usr/bin/true"), id: 1, title: "Game")), small = try #require(apps.picture(of: window, size: 64))
        #expect(apps.picture(of: window, size: 64) === small)
        apps.forgetIcon(of: 999_999)
        #expect(apps.picture(of: entry, size: 64) !== first)
        let next = try #require(apps.picture(of: window, size: 64))
        #expect(next !== small)
        apps.drawAgain(999_999)
        #expect(apps.picture(of: window, size: 64) !== next, "its icon was found later")
    }

    /// A folder never hides that there is more in it than can be seen.
    @Test func aFolderTellsHowManyFilesAreNotShown() async throws {
        let files = FileManager.default, home = files.temporaryDirectory.appending(path: "CoveDockTest-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: home) }
        for number in 0..<230 { try Data().write(to: home.appending(path: "\(number).txt")) }
        let found = await FolderPanel.read(home.path, .name)
        #expect(found.count == 230)
        func title(_ count: Int, _ view: Choices.FolderView) -> String { FolderContent(folder: home, files: Array(found.prefix(min(count, 200))), view: view, room: 1000, total: count) { _ in }.folderTitle }
        #expect(title(9, .fan) == text("Open in Cove") && title(200, .grid) == text("Open in Cove"))
        #expect(title(230, .fan) == String(format: text("%@ more in Cove"), "221") && title(230, .grid) == String(format: text("%@ more in Cove"), "30"))
        for view in [Choices.FolderView.fan, .grid, .list] {
            let size = NSHostingView(rootView: FolderContent(folder: home, files: Array(found.prefix(200)), view: view, room: 700, total: 12_345) { _ in }).fittingSize
            #expect(size.width < 900 && size.height <= 700)
        }
    }

    /// Such as Downloads that were moved to another disk.
    @Test func aLinkedFolderShowsWhatIsInIt() async throws {
        let files = FileManager.default, home = files.temporaryDirectory.appending(path: "CoveDockTest-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: home.appending(path: "Real"), withIntermediateDirectories: true)
        defer { try? files.removeItem(at: home) }
        try Data().write(to: home.appending(path: "Real/a.txt"))
        try files.createSymbolicLink(at: home.appending(path: "Link"), withDestinationURL: home.appending(path: "Real"))
        for name in ["Real", "Link"] {
            for order in [Choices.FolderOrder.name, .added] { #expect(await FolderPanel.read(home.appending(path: name).path, order).map(\.lastPathComponent) == ["a.txt"], "\(name)") }
        }
    }

    /// A folder is removed and dragged in again before its icon is gone: for a moment there are two of them.
    @Test func aThingThatComesBackAtOnceLeavesNoSecondIcon() throws {
        let (view, window) = make(), board = NSPasteboard(name: .init("CoveDockTest.\(UUID().uuidString)")), folder = DockEntry.folder("/usr")
        defer { board.releaseGlobally() }
        view.show(entries.dropLast() + [folder, .trash])
        run(view, 1)
        view.show(entries)
        run(view, 0.03)
        board.writeObjects([URL(filePath: "/usr", directoryHint: .isDirectory) as NSURL])
        let line = try #require(view.tiles.firstIndex { $0.entry == .separator(1) })
        let drag = Drag(board, window, NSPoint(x: view.bounds.midX + view.places[line].end + 1, y: 40))
        _ = view.draggingUpdated(drag)
        #expect(view.tiles.count { $0.entry == folder } == 2)
        #expect(view.performDragOperation(drag))
        view.show(entries.dropLast() + [folder, .trash])
        run(view, 1)
        #expect(view.tiles.map(\.entry) == entries.dropLast() + [folder, .trash])
        #expect(view.icons.layer?.sublayers?.count == view.tiles.count * 4)
    }

    @Test func aFolderIsTheSameWithAndWithoutSlash() {
        let before = Choices.folders
        defer { Choices.folders = before }
        Choices.folders = ["/usr/", "/", "/etc/hosts"]
        #expect(Choices.folders == ["/usr", "/", "/etc/hosts"])
        // Held over the Dock, the folder is already there, so there is no room for it.
        let (view, window) = make(), board = NSPasteboard(name: .init("CoveDockTest.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        view.show([.app(DockApp(id: "test.Chess", path: "/System/Applications/Chess.app")), .separator(1)] + Choices.folders.map(DockEntry.folder) + [.trash])
        run(view, 1)
        board.writeObjects([URL(filePath: "/usr", directoryHint: .isDirectory) as NSURL])
        let count = view.tiles.count
        _ = view.draggingUpdated(Drag(board, window, NSPoint(x: view.bounds.midX + view.places[1].end, y: 40)))
        #expect(view.tiles.count == count)
        view.draggingExited(nil)
    }

    @Test func aStackIsUpToDateAfterItsFolderWasMadeAnew() async throws {
        try await ChoicesTurn.take()
        defer { ChoicesTurn.give() }
        let folder = FileManager.default.temporaryDirectory.appending(path: "CoveDockTest-\(UUID().uuidString)"), path = folder.path, files = FileManager.default, stacks = FolderStacks.shared, before = Choices.folders
        defer { Choices.folders = before; try? files.removeItem(at: folder) }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("a".utf8).write(to: folder.appending(path: "a.txt"))
        Choices.folders = [path]
        Choices.set(Choices.FolderLook.stack, for: path)
        func wait(_ isStack: Bool) async throws -> Bool {
            for _ in 0..<60 { if (stacks.stack(of: path).picture != nil) == isStack { return true }; try await Task.sleep(for: .milliseconds(100)) }
            return false
        }
        #expect(try await wait(true))
        try files.removeItem(at: folder)
        #expect(try await wait(false))
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("b".utf8).write(to: folder.appending(path: "b.txt"))
        #expect(try await wait(true))
    }

    @Test func aStackShowsItsFirstFileInFront() throws {
        func plain(_ color: NSColor) -> NSImage { NSImage(size: NSSize(width: 64, height: 64), flipped: false) { color.setFill(); $0.fill(); return true } }
        let stack = FolderStacks.draw([plain(.red), plain(.green), plain(.blue)])
        let picture = try #require(stack.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        func color(_ height: Double) -> NSColor? { picture.colorAt(x: picture.pixelsWide / 2, y: Int(Double(picture.pixelsHigh) * (1 - height)))?.usingColorSpace(.deviceRGB) }
        #expect(try #require(color(0.5)).redComponent > 0.8)
        #expect(try #require(color(0.89)).greenComponent > 0.7)
        #expect(try #require(color(0.95)).blueComponent > 0.8)
    }

    @Test func pointingAtAnIconIsToldOnce() {
        let (view, _) = make()
        var told: [DockEntry?] = []
        view.onHover = { entry, _ in told.append(entry) }
        view.pointer = point(view, 1)
        run(view, 1)
        view.pointer = nil
        run(view, 1)
        #expect(told == [entries[1], nil])
    }

    @Test func droppedFilesLandInTheFolder() async throws {
        let files = FileManager.default, root = files.temporaryDirectory.appending(path: "CoveDockDrop-\(UUID().uuidString)", directoryHint: .isDirectory)
        let goal = root.appending(path: "Goal", directoryHint: .isDirectory)
        try files.createDirectory(at: goal, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        let moved = root.appending(path: "moved.txt"), copied = root.appending(path: "copied.txt")
        for file in [moved, copied] { try Data(file.lastPathComponent.utf8).write(to: file) }
        DockActions.dropped([moved], .folder(goal.path), .move)
        DockActions.dropped([copied], .folder(goal.path), .copy)
        for _ in 0..<40 where (try? files.contentsOfDirectory(atPath: goal.path).count) != 2 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try String(contentsOf: goal.appending(path: "moved.txt"), encoding: .utf8) == "moved.txt")
        #expect(try String(contentsOf: goal.appending(path: "copied.txt"), encoding: .utf8) == "copied.txt")
        #expect(!files.fileExists(atPath: moved.path) && files.fileExists(atPath: copied.path))
    }

    @Test func previewsFitTheirWindows() throws {
        let app = DockApp(id: "com.apple.Notes", path: "/System/Applications/Notes.app"), model = PreviewModel(app: app, height: 130, room: 1200)
        func item(_ id: Int, _ width: CGFloat, _ height: CGFloat, isShrunk: Bool = false) -> Windows.Item {
            Windows.Item(id: id, title: "Ein sehr langer Titel für ein kleines Fenster \(id)", isShrunk: isShrunk, isFront: false, element: nil, frame: CGRect(x: 0, y: 0, width: width, height: height))
        }
        model.set([(item(1, 1600, 1000), nil), (item(2, 500, 1000, isShrunk: true), nil)])
        let host = NSHostingView(rootView: PreviewContent(model: model))
        // The first in its true shape, the second not narrower than three quarters of its height.
        #expect(abs(host.fittingSize.width - (208 + 98 + 24 + 6 + 20)) < 2, "\(host.fittingSize)")
        model.set((1...14).map { (item($0, 1600, 1000), nil) })
        #expect(model.rows.map(\.count) == [5, 5, 4])
        #expect(!model.isList)
        // More than three rows of pictures become a list of titles, which does not grow without end.
        model.set((1...40).map { (item($0, 1600, 1000), nil) })
        #expect(model.isList)
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize.width < 400 && host.fittingSize.height < 450, "\(host.fittingSize)")
    }

    /// Real events of the mouse, sent to a preview in its own window.
    /// A Mac has one mouse: while one test holds its button, a click of another one gets lost.
    private static var isMouseTaken = false
    private func takeMouse() async throws {
        while Self.isMouseTaken { try await Task.sleep(for: .milliseconds(10)) }
        Self.isMouseTaken = true
    }

    @Test func previewsAnswerTheMouse() async throws {
        try await takeMouse()
        defer { Self.isMouseTaken = false }
        let model = PreviewModel(app: DockApp(id: "com.apple.Notes", path: "/System/Applications/Notes.app"), height: 130, room: 1200)
        // Any element will do: it stands for the right to control the window.
        model.set((1...2).map { (Windows.Item(id: $0, title: "Window \($0)", isShrunk: false, isFront: false, element: AXUIElementCreateSystemWide(), frame: CGRect(x: 0, y: 0, width: 1600, height: 1000)), nil) })
        var told: [String] = []
        model.act = { told.append("\($0.id) \($1)") }
        model.actOnApp = { told.append("\($0)") }
        model.onDrag = { window, isOver in if isOver || told.last != "drag \(window.id)" { told.append(isOver ? "drop \(window.id)" : "drag \(window.id)") } }
        let host = PreviewHost(rootView: PreviewContent(model: model))
        host.onMove = { model.move(to: $0) }
        host.onMiddleClick = { told.append("middle \(model.pointed ?? 0)") }
        host.onRightClick = { _ in told.append("menu \(model.pointed ?? 0)") }
        let panel = NSPanel(contentRect: NSRect(origin: NSPoint(x: 300, y: 300), size: host.fittingSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = host
        panel.orderFrontRegardless()
        defer { panel.close() }
        // The machines of GitHub draw much slower.
        let isSlow = ProcessInfo.processInfo.environment["CI"] != nil
        try await settle(model, host)
        let height = host.bounds.height, width = host.bounds.width
        func send(_ kind: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) async throws {
            let event = try #require(NSEvent.mouseEvent(with: kind, location: NSPoint(x: x, y: height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            switch kind {
            case .mouseMoved: host.mouseMoved(with: event)
            case .otherMouseUp: host.onMiddleClick()
            case .rightMouseDown: host.rightMouseDown(with: event)
            default: panel.sendEvent(event)
            }
            try await Task.sleep(for: .milliseconds(isSlow ? 350 : 60))
        }
        /// Every click has an answer. On a busy machine the button may not be drawn yet, so it is tried again.
        func click(_ x: CGFloat, _ y: CGFloat) async throws {
            let before = told.count
            for _ in 1...3 where told.count == before {
                try await send(.mouseMoved, x, y)
                try await send(.leftMouseDown, x, y)
                try await send(.leftMouseUp, x, y)
                let end = Date.now + 3
                while told.count == before, Date.now < end { try await Task.sleep(for: .milliseconds(20)) }
            }
        }
        let first = try #require(model.places[1]), second = try #require(model.places[2])
        try await click(first.midX, first.midY)
        try await send(.rightMouseDown, first.midX, first.midY)
        // The buttons of the second window: 6 to the picture, 6 + 5 to the first button, 20 from one to the next.
        for number in 0...3 { try await click(second.minX + 24 + CGFloat(number) * 20, second.minY + 24) }
        // The buttons of the app, from the right: 10 + 6 to the last one, 24 from one to the next.
        for number in 0...3 { try await click(width - 27 - CGFloat(number) * 24, 20) }
        try await send(.leftMouseDown, first.midX, first.midY)
        for step in 1...4 { try await send(.leftMouseDragged, first.midX, first.midY - CGFloat(step) * 40) }
        try await send(.leftMouseUp, first.midX, first.midY - 160)
        #expect(told == ["1 show", "menu 1", "2 close", "2 shrink", "2 fill", "forceQuit", "forceQuit", "quit", "hide", "closeAll", "drag 1", "drop 1"], "\(told)")
    }

    /// Until all windows have their place and nothing moves any more. With much else to do, that takes longer.
    private func settle(_ model: PreviewModel, _ host: NSView) async throws {
        var same = 0, last = model.places
        for _ in 0..<150 where same < 3 {
            try await Task.sleep(for: .milliseconds(20))
            host.layoutSubtreeIfNeeded()
            let now = model.places, isWhole = model.isList || model.windows.allSatisfy { now[$0.id] != nil }
            same = isWhole && now == last ? same + 1 : 0
            last = now
        }
    }

    /// The pointer stays where it is while the window under it is closed and the next one takes its place.
    @Test func theNextWindowIsUnderThePointerAfterClosingOne() async throws {
        let model = PreviewModel(app: DockApp(id: "a", path: "/System/Applications/Notes.app"), height: 130, room: 1200)
        func items(_ ids: [Int]) -> [(Windows.Item, CGImage?)] { ids.map { (Windows.Item(id: $0, title: "Window \($0)", isShrunk: false, isFront: false, element: nil, frame: CGRect(x: 0, y: 0, width: 1600, height: 1000)), nil) } }
        model.set(items([1, 2, 3]))
        let host = PreviewHost(rootView: PreviewContent(model: model))
        host.onMove = { model.move(to: $0) }
        let panel = NSPanel(contentRect: NSRect(origin: NSPoint(x: 300, y: 300), size: host.fittingSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = host
        panel.orderFrontRegardless()
        defer { panel.close() }
        try await settle(model, host)
        let first = try #require(model.places[1]), point = panel.convertPoint(toScreen: NSPoint(x: first.midX, y: host.bounds.height - first.midY))
        host.look(at: point)
        #expect(model.pointed == 1)
        model.set(items([2, 3]))
        host.layoutSubtreeIfNeeded()
        try await settle(model, host)
        host.look(at: point)
        #expect(model.pointed == 2)
        host.look(at: NSPoint(x: 10, y: 10))
        #expect(model.pointed == nil && !model.isOver)
    }

    /// Windows come, go and change while the pointer moves and clicks. A click always reaches the window under the pointer.
    @Test(arguments: [0.0, 90, 130]) func previewsSurviveAnything(height: Double) async throws {
        var random = Numbers(state: 5 + UInt64(height)), told: Int?, known: [Int: (Windows.Item, CGImage?)] = [:], next = 1, clicks = 0
        let model = PreviewModel(app: DockApp(id: "a", path: "/System/Applications/Notes.app"), height: height, room: 900, tall: 700), isSlow = ProcessInfo.processInfo.environment["CI"] != nil
        model.act = { window, deed in if case .show = deed { told = window.id } }
        let picture = try #require(NSImage(systemSymbolName: "star", accessibilityDescription: nil)?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let host = PreviewHost(rootView: PreviewContent(model: model))
        host.onMove = { model.move(to: $0) }
        let panel = NSPanel(contentRect: NSRect(x: 200, y: 200, width: 300, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = host
        panel.orderFrontRegardless()
        defer { panel.close() }
        for _ in 0..<(isSlow ? 12 : 60) {
            for _ in 0..<Int.random(in: 1...4, using: &random) {
                if Int.random(in: 0..<5, using: &random) < 3 || known.isEmpty {
                    // Some have no number of their own, some no picture, some no size.
                    let id = Int.random(in: 0..<6, using: &random) == 0 ? -next : next
                    next += 1
                    let frame = Bool.random(using: &random) ? CGRect(x: 0, y: 0, width: .random(in: 100...3000, using: &random), height: .random(in: 60...2000, using: &random)) : nil
                    known[id] = (Windows.Item(id: id, title: String(repeating: "Title ", count: .random(in: 1...20, using: &random)), isShrunk: Bool.random(using: &random), isFront: false, element: nil, frame: frame), Bool.random(using: &random) ? picture : nil)
                } else { known.removeValue(forKey: known.keys.sorted().randomElement(using: &random)!) }
            }
            let now = known.keys.sorted().map { known[$0]! }
            model.set(now)
            host.layoutSubtreeIfNeeded()
            panel.setContentSize(host.fittingSize)
            try await settle(model, host)
            #expect(model.rows.flatMap(\.self).map(\.id) == now.map(\.0.id), "every window once, in its order")
            #expect(model.pictures.keys.allSatisfy { known[$0] != nil })
            #expect(host.fittingSize.width <= 960 && host.fittingSize.height <= 700)
            // On a list only the visible part counts.
            guard let window = now.randomElement(using: &random)?.0, let place = model.places[window.id], !model.isList || model.listArea?.contains(CGPoint(x: place.midX, y: place.midY)) == true else { continue }
            let point = NSPoint(x: place.midX, y: host.bounds.height - place.midY)
            try await takeMouse()
            defer { Self.isMouseTaken = false }
            host.look(at: panel.convertPoint(toScreen: point))
            #expect(model.pointed == window.id)
            told = nil
            for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { panel.sendEvent(try #require(NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))) }
            // The other tests run at the same time, so the answer can take a moment.
            for _ in 0..<100 where told == nil { try await Task.sleep(for: .milliseconds(20)) }
            #expect(told == window.id, "\(told.map(String.init) ?? "nothing") instead of \(window.id)")
            clicks += 1
        }
        #expect(clicks >= 3)
    }

    @Test func filledWindowsLeaveRoomForOneDockOnly() {
        let screen = NSRect(x: -1080, y: -200, width: 1080, height: 1920), visible = NSRect(x: -1080, y: -200, width: 1080, height: 1890)
        #expect(Previews.free(visible, on: screen, side: .bottom, depth: 100) == NSRect(x: -1080, y: -100, width: 1080, height: 1790))
        #expect(Previews.free(visible, on: screen, side: .left, depth: 100) == NSRect(x: -980, y: -200, width: 980, height: 1890))
        #expect(Previews.free(visible, on: screen, side: .right, depth: 100) == NSRect(x: -1080, y: -200, width: 980, height: 1890))
        // Apple's Dock already takes 120 at the same edge.
        let less = NSRect(x: -1080, y: -80, width: 1080, height: 1770)
        #expect(Previews.free(less, on: screen, side: .bottom, depth: 100) == less)
    }

    @Test func aShrunkWindowKeepsItsLastPicture() throws {
        let model = PreviewModel(app: DockApp(id: "a", path: "/"), height: 130, room: 1200)
        let context = try #require(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        var item = Windows.Item(id: 1, title: "a", isShrunk: false, isFront: false, element: nil)
        model.set([(item, context.makeImage())])
        item.isShrunk = true
        model.set([(item, nil)])
        #expect(model.pictures[1] != nil)
        model.set([])
        #expect(model.pictures.isEmpty)
    }

    /// The picture at the top of the GitHub page: this Dock and its preview as they are, in front of a drawn bay. See scripts/pictures.sh.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["DOCK_PAGE"] != nil)) func drawThePictureForThePage() async throws {
        let folder = try #require(ProcessInfo.processInfo.environment["DOCK_PAGE"]), screen = NSScreen.screens[0].frame
        let place = NSRect(x: (screen.width - 1300) / 2, y: 110, width: 1300, height: 600)
        func window(_ frame: NSRect, _ view: NSView, _ level: Int) -> NSWindow {
            let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.isOpaque = false
            window.backgroundColor = .clear
            window.appearance = NSAppearance(named: .darkAqua)
            window.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + level)
            window.contentView = view
            window.orderFrontRegardless()
            return window
        }
        func picture(_ name: String) throws -> NSImage { try #require(NSImage(contentsOfFile: "\(folder)/\(name).png")) }
        let bay = NSImageView(image: try picture("bay"))
        bay.imageScaling = .scaleAxesIndependently

        func app(_ id: String, _ path: String) -> DockEntry { .app(DockApp(id: id, path: path)) }
        let cove = DockApp(id: "app.cove.Cove", path: "/Applications/Cove.app")
        let system = ["Mail", "Calendar", "Notes", "Music", "Photos", "Maps", "Messages"].map { app($0 == "Calendar" ? CalendarIcon.id : "com.apple.\($0)", "/System/Applications/\($0).app") }
        let entries = [app("com.apple.Safari", "/Applications/Safari.app")] + system[..<4] + [.app(cove)] + system[4...] + [.separator(1), .folder("/Library"), .trash]
        let dock = DockView(frame: NSRect(x: 0, y: 0, width: 1300, height: 300), layout: DockLayout(tile: 64, largest: 96), side: .bottom)
        dock.isCalm = false
        dock.show(entries)
        dock.isShown = true
        dock.isHeld = true
        run(dock, 1)
        var icon = NSRect.zero
        dock.onHover = { entry, frame in if entry == .app(cove) { icon = frame } }
        let pointer = try #require(stride(from: CGFloat(200), to: 1100, by: 5).first { x in
            dock.pointer = NSPoint(x: x, y: 40)
            run(dock, 0.1)
            return icon != .zero
        }) + 34
        dock.pointer = NSPoint(x: pointer, y: 40)
        run(dock, 1)

        let model = PreviewModel(app: cove, height: 160, room: 1100)
        model.set(try [("photos", "Photos"), ("list", "Projects"), ("letters", "Letters")].enumerated().map { number, one in
            let image = try #require(try picture(one.0).cgImage(forProposedRect: nil, context: nil, hints: nil))
            return (Windows.Item(id: number, title: one.1, isShrunk: false, isFront: number == 0, element: AXUIElementCreateSystemWide(), frame: CGRect(x: 0, y: 0, width: image.width, height: image.height)), image)
        })
        let host = NSHostingView(rootView: PreviewContent(model: model)), size = host.fittingSize
        let left = place.minX + max(24, pointer - size.width / 2)
        let windows = [
            window(place, bay, 1),
            window(NSRect(x: place.minX, y: place.minY, width: 1300, height: 300), dock, 2),
            window(NSRect(origin: NSPoint(x: left, y: place.minY + icon.maxY + 10), size: size), host, 3),
        ]
        try await Task.sleep(for: .milliseconds(400))
        let first = try #require(model.places[0])
        model.move(to: CGPoint(x: first.midX, y: first.midY))
        let arrow = NSCursor.arrow.image
        let mouse = window(NSRect(x: left + first.midX + 20, y: place.minY + icon.maxY + 10 + size.height - first.midY - 40, width: arrow.size.width * 1.3, height: arrow.size.height * 1.3), NSImageView(image: arrow), 4)
        (mouse.contentView as? NSImageView)?.imageScaling = .scaleProportionallyUpOrDown
        run(dock, 0.5)
        try await Task.sleep(for: .milliseconds(700))
        let capture = Process()
        capture.executableURL = URL(filePath: "/usr/sbin/screencapture")
        capture.arguments = ["-x", "-R\(Int(place.minX)),\(Int(screen.height - place.maxY)),1300,600", folder + "/top.png"]
        try capture.run()
        capture.waitUntilExit()
        for window in windows + [mouse] { window.close() }
    }

    /// The preview of real windows, made here, as a picture.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["DOCK_PREVIEW"] != nil)) func showRealPreview() async throws {
        let folder = try #require(ProcessInfo.processInfo.environment["DOCK_PREVIEW"])
        let looks: [(String, NSColor, NSRect)] = [("Entwurf", .systemTeal, NSRect(x: 100, y: 500, width: 900, height: 560)), ("Notizen vom Montag", .systemOrange, NSRect(x: 300, y: 450, width: 420, height: 620)), ("Übersicht", .systemIndigo, NSRect(x: 800, y: 400, width: 1000, height: 420))]
        let windows = looks.map { title, color, frame in
            let window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.title = title
            window.backgroundColor = color
            window.orderFrontRegardless()
            return window
        }
        try await Task.sleep(for: .milliseconds(600))
        let start = CACurrentMediaTime(), found = await Windows.shared.all(of: .current, largest: 520), time = CACurrentMediaTime() - start
        print("PREVIEW \(found.count) windows, \(found.filter { $0.1 != nil }.count) pictures in \(Int(time * 1000)) ms")
        let model = PreviewModel(app: DockApp(id: "com.apple.Notes", path: "/System/Applications/Notes.app"), height: 130, room: 1200)
        model.set(found.filter { item, _ in looks.contains { $0.0 == item.title } }.map { item, picture in
            var item = item
            item.element = AXUIElementCreateSystemWide()
            item.isElsewhere = false
            return (item, picture)
        })
        let host = NSHostingView(rootView: PreviewContent(model: model))
        let panel = NSWindow(contentRect: NSRect(origin: NSPoint(x: 700, y: 110), size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .popUpMenu
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.contentView = host
        panel.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(300))
        let place = try #require(model.windows.first.flatMap { model.places[$0.id] })
        model.move(to: CGPoint(x: place.midX, y: place.midY))
        #expect(model.pointed == model.windows.first?.id)
        try await Task.sleep(for: .milliseconds(300))
        let frame = panel.frame.insetBy(dx: -20, dy: -20), capture = Process()
        capture.executableURL = URL(filePath: "/usr/sbin/screencapture")
        capture.arguments = ["-x", "-R\(Int(frame.minX)),\(Int(NSScreen.screens[0].frame.height - frame.maxY)),\(Int(frame.width)),\(Int(frame.height))", folder + "/preview.png"]
        try capture.run()
        capture.waitUntilExit()
        panel.close()
        for window in windows { window.close() }
    }

    /// Pictures at given places of the pointer on a plain background, to lay over pictures of Apple's Dock.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["DOCK_COMPARE"] != nil)) func compare() throws {
        let environment = ProcessInfo.processInfo.environment, folder = environment["DOCK_COMPARE"]!, screen = NSScreen.screens[0].frame
        let frame = NSRect(x: 0, y: 0, width: screen.width, height: 330)
        func window(_ color: NSColor) -> NSWindow {
            let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.backgroundColor = color
            window.isOpaque = color != .clear
            window.level = .floating
            window.setFrame(frame, display: true)
            window.orderFrontRegardless()
            return window
        }
        let back = window(NSColor(srgbRed: 0.1, green: 0.8, blue: 0.3, alpha: 1)), front = window(.clear)
        defer { back.orderOut(nil); front.orderOut(nil) }
        let view = DockView(frame: NSRect(origin: .zero, size: frame.size), layout: DockLayout(tile: 70, largest: 100))
        view.isCalm = false
        front.contentView = view
        view.show((environment["DOCK_APPS"] ?? "").split(separator: ":").map { .app(DockApp(id: "test.\($0)", path: String($0))) } + [.separator(1), .trash])
        view.isShown = true
        for tile in view.tiles where tile.entry.app != nil { tile.dot.isHidden = false }
        for tile in view.tiles where tile.entry.app?.path.hasSuffix("System Settings.app") == true { tile.badge.isHidden = false; tile.number.string = "1" }
        if let name = environment["DOCK_LOOK"] { view.appearance = NSAppearance(named: name == "light" ? .aqua : .darkAqua) }
        for place in [nil, 0.0, -186, 200, 376, -450] {
            view.pointer = place.map { NSPoint(x: view.bounds.midX + $0, y: 51) }
            RunLoop.main.run(until: .now + 0.8)
            let tool = Process()
            tool.executableURL = URL(filePath: "/usr/sbin/screencapture")
            tool.arguments = ["-x", "-R600,\(Int(screen.height) - 330),1360,330", folder + "/mine\(place.map { String(Int($0)) } ?? "rest").png"]
            try tool.run()
            tool.waitUntilExit()
        }
        // Eight seconds of rest, then eight of sweeping over it: how much work it is here and for the program that draws the screen.
        let glass = view.subviews.compactMap { $0 as? DockBar }.first
        var wrong = 0, count = 0
        func used() throws -> (Double, Double) {
            var own = rusage()
            getrusage(RUSAGE_SELF, &own)
            let tool = Process(), pipe = Pipe()
            tool.executableURL = URL(filePath: "/bin/sh")
            tool.arguments = ["-c", "ps -o time= -p $(pgrep -x WindowServer)"]
            tool.standardOutput = pipe
            try tool.run()
            tool.waitUntilExit()
            let parts = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":").compactMap { Double($0) }
            return (Double(own.ru_utime.tv_sec + own.ru_stime.tv_sec) + Double(own.ru_utime.tv_usec + own.ru_stime.tv_usec) / 1e6, parts.reduce(0) { $0 * 60 + $1 })
        }
        for isSweeping in [false, true] {
            view.pointer = nil
            RunLoop.main.run(until: .now + 0.5)
            let before = try used(), start = Date.now
            while Date.now < start + 8 {
                if isSweeping { view.pointer = NSPoint(x: view.bounds.midX + 450 * sin(-start.timeIntervalSinceNow * 2), y: 51) }
                RunLoop.main.run(until: .now + 0.008)
                count += 1
                if glass?.isTuned != true { wrong += 1 }
            }
            let after = try used()
            print("SWEEP \(isSweeping ? "moving" : "still"): Dock \(((after.0 - before.0) / 8 * 1000).rounded() / 10) %, screen \(((after.1 - before.1) / 8 * 1000).rounded() / 10) %, glass wrong in \(wrong) of \(count)")
        }
        #expect(wrong == 0)
    }

    @Test func growsOnlyWhenWanted() {
        let (view, _) = make()
        view.pointer = point(view, 2)
        run(view, 0.5)
        let large = view.places.map(\.size).max()!
        view.grows = false
        run(view, 0.5)
        #expect(view.places.map(\.size).max()! == 70)
        view.grows = true
        run(view, 0.5)
        #expect(view.places.map(\.size).max()! == large && large > 100)
    }

    @Test(arguments: [DockSide.bottom, .left, .right]) func theDividingLineChangesTheSize(side: DockSide) throws {
        let before = Choices.tile
        defer { Choices.tile = before }
        let (view, window) = make(side: side), line = try #require(view.tiles.firstIndex { $0.entry.isSeparator })
        let middle = view.places[line].middle
        func at(_ away: CGFloat) -> NSPoint {
            switch side {
            case .bottom: NSPoint(x: view.bounds.midX + middle, y: away)
            case .left: NSPoint(x: away, y: view.bounds.midY - middle)
            case .right: NSPoint(x: view.bounds.width - away, y: view.bounds.midY - middle)
            }
        }
        func event(_ type: NSEvent.EventType, _ point: NSPoint, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        view.mouseDown(with: try event(.leftMouseDown, at(40)))
        view.mouseDragged(with: try event(.leftMouseDragged, at(55)))
        #expect(Choices.tile == 85, "away from the edge is larger")
        view.mouseDragged(with: try event(.leftMouseDragged, at(20)))
        #expect(Choices.tile == 50)
        view.mouseDragged(with: try event(.leftMouseDragged, at(55), .option))
        #expect(Choices.tile == 64, "Option takes the nearest of 16, 32, 64 and 128")
        view.mouseDragged(with: try event(.leftMouseDragged, at(75), .option))
        #expect(Choices.tile == 128)
        view.mouseDragged(with: try event(.leftMouseDragged, at(900)))
        #expect(Choices.tile == 128, "never larger than Apple allows")
        view.mouseUp(with: try event(.leftMouseUp, at(900)))
        #expect(!view.isBusy)
    }

    @Test func filesHeldOverAnAppOpenItOnce() async throws {
        let (view, window) = make(), board = NSPasteboard(name: .init("CoveDockTest.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        board.clearContents()
        board.writeObjects([URL(filePath: "/etc/hosts") as NSURL])
        var opened: [DockEntry] = []
        view.onSpring = { opened.append($0) }
        // Only passing by.
        _ = view.draggingEntered(Drag(board, window, point(view, 1)))
        try await Task.sleep(for: .milliseconds(80))
        view.draggingExited(nil)
        try await Task.sleep(for: .seconds(1.5))
        #expect(opened.isEmpty)
        // Resting there, with a hand that is not quite still.
        for step in 0..<20 {
            let place = point(view, 2)
            #expect(view.draggingUpdated(Drag(board, window, NSPoint(x: place.x + Double(step % 3), y: place.y))) != [])
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(opened == [view.tiles[2].entry])
        view.draggingExited(nil)
        #expect(!view.isBusy)
    }

    @Test func anUpdatedAppGetsItsNewIconAndAMissingOneAQuestionMark() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "CoveDockTest-\(UUID().uuidString)"), files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        let app = folder.appending(path: "Thing.app"), entry = DockEntry.app(DockApp(id: "test.thing", path: app.path))
        func pixels() throws -> Data {
            let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 256, bitsPerPixel: 32)
            let context = try #require(picture.flatMap(NSGraphicsContext.init(bitmapImageRep:))), layer = CALayer()
            layer.frame = NSRect(x: 0, y: 0, width: 64, height: 64)
            layer.contents = try #require(OpenApps.shared.picture(of: entry, size: 64))
            layer.render(in: context.cgContext)
            return Data(bytes: try #require(picture?.bitmapData), count: 64 * 256)
        }
        let missing = try pixels()
        try files.copyItem(at: URL(filePath: "/System/Applications/Notes.app"), to: app)
        let first = try pixels()
        #expect(first != missing)
        #expect(first.contains { $0 != 0 } && missing.contains { $0 != 0 })
        #expect(OpenApps.shared.picture(of: entry, size: 64) === OpenApps.shared.picture(of: entry, size: 64), "drawn only once")
        try files.removeItem(at: app)
        #expect(try pixels() == missing)
        try files.copyItem(at: URL(filePath: "/System/Applications/Mail.app"), to: app)
        // As every update has. macOS itself goes by the date.
        try files.setAttributes([.modificationDate: Date.now], ofItemAtPath: app.path)
        #expect(try pixels() != first)
    }

    @Test(arguments: DockSide.allCases) func longNamesStayInside(side: DockSide) {
        let area = NSRect(x: 0, y: 0, width: side == .bottom ? 500 : 420, height: 400), label = DockLabel()
        for title in ["A", "Google Chrome", String(repeating: "Very long name ", count: 30)] {
            for x in side == .bottom ? [10.0, 250, 490] : [side == .left ? 110.0 : 310] {
                label.show(title, at: NSPoint(x: x, y: 200), side: side, in: area)
                #expect(area.contains(label.frame), "\(title.prefix(12)) at \(x)")
                #expect(label.frame.contains(NSPoint(x: min(max(x, label.frame.minX), label.frame.maxX - 1), y: 200)))
            }
        }
    }

    @Test func aSecondClickBeforeTheFolderIsReadClosesItAgain() async throws {
        let screen = try #require(NSScreen.screens.first), dock = DockController(screen: screen), panel = FolderPanel.shared
        defer { dock.close() }
        let icon = NSRect(x: screen.frame.midX, y: 5, width: 70, height: 70)
        panel.toggle("/System/Applications", icon: icon, dock: dock)
        panel.toggle("/System/Applications", icon: icon, dock: dock)
        try await Task.sleep(for: .milliseconds(400))
        #expect(!dock.view.isHeld, "nothing opened behind the back of the user")
        panel.toggle("/System/Applications", icon: icon, dock: dock)
        for _ in 0..<50 where !dock.view.isHeld { try await Task.sleep(for: .milliseconds(100)) }
        #expect(dock.view.isHeld)
        panel.close()
        #expect(!dock.view.isHeld)
    }

    @Test func theMouseElsewhereCostsNothing() throws {
        let screen = try #require(NSScreen.screens.first), dock = DockController(screen: screen)
        defer { dock.close() }
        let elsewhere = NSPoint(x: screen.frame.midX, y: screen.frame.midY)
        dock.pointerMoved(to: elsewhere, hides: false, grows: true)
        let start = CACurrentMediaTime()
        for step in 0..<10_000 { dock.pointerMoved(to: NSPoint(x: elsewhere.x + Double(step % 50), y: elsewhere.y), hides: false, grows: true) }
        let time = (CACurrentMediaTime() - start) / 10_000 * 1e6
        print("MOUSE \(time) µs for one movement")
        #expect(time < 20)
    }

    @Test func voiceOverFindsAndPressesEveryIcon() throws {
        let (view, _) = make()
        run(view, 0.5)
        let items = try #require(view.accessibilityChildren() as? [NSAccessibilityElement])
        #expect(items.count == view.tiles.count { !$0.entry.isSeparator })
        #expect(items.allSatisfy { $0.accessibilityLabel()?.isEmpty == false })
        var clicked: DockEntry?
        view.onClick = { entry, _, _ in clicked = entry }
        #expect(items[0].accessibilityPerformPress())
        #expect(clicked == view.tiles[0].entry)
    }

    /// Filmed on Apple's Dock: how high its upper edge stands above the screen edge, and how long after the start.
    @Test func slidesLikeApplesDock() {
        let (view, _) = make()
        view.isShown = false
        run(view, 1)
        func top() -> CGFloat { view.subviews.compactMap { $0 as? DockBar }.first!.bar.maxY }
        let films: [(Bool, [(Double, CGFloat)])] = [
            (true, [(0.226, 22), (0.261, 43), (0.289, 58), (0.309, 67), (0.331, 76), (0.366, 89), (0.401, 95)]),
            (false, [(0.027, 94), (0.047, 88), (0.082, 75), (0.117, 62), (0.152, 42), (0.187, 20)]),
        ]
        for (isShown, film) in films {
            view.isShown = isShown
            var time = 0.0
            for (moment, height) in film {
                while time < moment { view.advance(by: 0.001, at: CACurrentMediaTime()); time += 0.001 }
                #expect(abs(top() - height) <= 4, "\(isShown ? "in" : "out") after \(moment): \(top()) instead of \(height)")
            }
            run(view, 1)
        }
    }

    /// From the same film: the left end of the bar moves inwards by up to 59 points, together with the height that can still be seen.
    /// With "Reduce motion" everything is in its place at once.
    @Test func nothingGlidesWhenTheMacIsCalm() {
        let (view, _) = make()
        view.isCalm = true
        view.pointer = point(view, 2)
        view.advance(by: 1 / 60, at: 1)
        #expect(view.places[2].size > 100)
        var isGone = false
        view.onHidden = { isGone = true }
        view.show(Array(entries.dropFirst()))
        view.pointer = nil
        view.isShown = false
        for frame in 2..<5 { view.advance(by: 1 / 60, at: Double(frame)) }
        #expect(isGone && view.tiles.count == entries.count - 1)
    }

    @Test func iconsShrinkWhileItSlidesAway() {
        let (view, _) = make()
        run(view, 1)
        func bar() -> NSRect { view.subviews.compactMap { $0 as? DockBar }.first!.bar }
        let small = bar().width
        view.pointer = point(view, 4)
        run(view, 1)
        let large = bar().width
        #expect(large > small + 40)
        view.isShown = false
        view.pointer = nil
        var measured: [(CGFloat, CGFloat)] = []
        for _ in 0..<400 { view.advance(by: 0.001, at: CACurrentMediaTime()); measured.append((bar().maxY, (bar().width - small) / (large - small))) }
        for (height, growth) in [(86.0, 0.915), (73, 0.80), (56, 0.627), (41, 0.49)] as [(CGFloat, CGFloat)] {
            let near = measured.min { abs($0.0 - height) < abs($1.0 - height) }!
            #expect(abs(near.1 - growth) < 0.05, "at \(height): \(near.1) instead of \(growth)")
        }
        // The next time it comes out small and grows again.
        run(view, 1)
        view.isShown = true
        run(view, 1)
        #expect(abs(bar().width - small) <= 1)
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
            run(view, 1)
            #expect(view.places.count == count)
        }
    }

    /// Glass only shows in a real window, so this one opens for a moment behind all others. Only runs when asked for.
    private func picture(_ window: NSWindow, _ folder: String, _ name: String = "grown") throws {
        window.backgroundColor = NSColor(red: 0.25, green: 0.42, blue: 0.48, alpha: 1)
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: .now + 0.6)
        let tool = Process()
        tool.executableURL = URL(filePath: "/usr/sbin/screencapture")
        tool.arguments = ["-x", "-o", "-l\(window.windowNumber)", folder + "/\(name).png"]
        try tool.run()
        tool.waitUntilExit()
    }
}

/// Files dragged from elsewhere, without a mouse.
/// The same numbers in every run, so that a failure can be repeated.
private struct Numbers: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return state
    }
}

@MainActor private final class Drag: NSObject, @MainActor NSDraggingInfo {
    let draggingPasteboard: NSPasteboard, draggingDestinationWindow: NSWindow?, draggingLocation: NSPoint
    init(_ board: NSPasteboard, _ window: NSWindow, _ point: NSPoint) { draggingPasteboard = board; draggingDestinationWindow = window; draggingLocation = point }
    var draggingSourceOperationMask: NSDragOperation = [.copy, .generic, .move]
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}
