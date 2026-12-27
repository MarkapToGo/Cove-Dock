import AppKit
import DockCore
import ServiceManagement
import Combine
import SwiftUI

final class SettingsWindow {
    static let shared = SettingsWindow()
    private var window: NSWindow?

    func show() {
        let window = window ?? {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            window.title = text("Dock Settings")
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.isReleasedWhenClosed = false
            window.collectionBehavior = .moveToActiveSpace
            window.center()
            return window
        }()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}

/// The same choices as in Apple's "Desktop & Dock", in the same order, and below them those that only this Dock has.
struct SettingsView: View {
    var height = min(600, (NSScreen.main?.visibleFrame.height ?? 700) - 60)
    @AppStorage(Choices.tileKey) private var tile = 64.0
    @AppStorage(Choices.growsKey) private var grows = false
    @AppStorage(Choices.largestKey) private var largest = 100.0
    @AppStorage(Choices.sideKey) private var side = DockSide.bottom.rawValue
    @AppStorage(Choices.intoAppKey) private var intoApp = false
    @AppStorage(Choices.hidesKey) private var hides = false
    @AppStorage(Choices.jumpsKey) private var jumps = true
    @AppStorage(Choices.dotsKey) private var dots = true
    @AppStorage(Choices.recentKey) private var recent = false
    @AppStorage(Choices.everyScreenKey) private var everyScreen = true
    @AppStorage(Choices.previewsKey) private var previews = true
    @AppStorage(Choices.peekKey) private var peeks = true
    @AppStorage(Choices.previewHeightKey) private var previewHeight = 130.0
    @AppStorage(Choices.menuIconKey) private var menuIcon = true
    @AppStorage(Choices.drivesKey) private var drives = true
    @AppStorage(Choices.clickAgainKey) private var clickAgain = false
    @AppStorage(Choices.ownScreenKey) private var ownScreen = false
    @AppStorage(Choices.ownIconsKey) private var ownIcons = false
    @AppStorage(Choices.roundKey) private var roundIcons = false
    @StateObject private var system = SystemState()

    var body: some View {
        Form {
            // What is missing stands at the top.
            if needsPermission { permissions }
            Section(text("Dock")) {
                slider(text("Size"), $tile)
                Toggle(text("Magnification"), isOn: $grows)
                if grows { slider(text("Size under the pointer"), Binding { max(largest, Choices.grownSizes(tile).lowerBound) } set: { largest = $0 }, in: Choices.grownSizes(tile)) }
                Picker(text("Position on Screen"), selection: $side) {
                    Text(text("Left")).tag(DockSide.left.rawValue)
                    Text(text("Bottom")).tag(DockSide.bottom.rawValue)
                    Text(text("Right")).tag(DockSide.right.rawValue)
                }
                Picker(text("Minimize windows using"), selection: Binding { system.effect } set: { system.effect = $0; AppleDockKeeper.effect = $0 }) {
                    Text(text("Genie Effect")).tag("genie")
                    Text(text("Scale Effect")).tag("scale")
                }
                Toggle(text("Minimize windows into application icon"), isOn: $intoApp)
                Toggle(text("Automatically hide and show the Dock"), isOn: $hides)
                Toggle(text("Animate opening applications"), isOn: $jumps)
                Toggle(text("Show indicators for open applications"), isOn: $dots)
                Toggle(text("Show suggested and recent apps in Dock"), isOn: $recent)
            }
            Section(text("Window Previews")) {
                Toggle(isOn: $previews) {
                    Text(text("Show windows when pointing at an app"))
                    Text(text("Needs both permissions. Without Screen Recording you see icons instead of pictures."))
                }
                if previews {
                    Picker(text("Size of the pictures"), selection: $previewHeight) {
                        Text(text("Titles only")).tag(0.0)
                        Text(text("Small")).tag(100.0)
                        Text(text("Medium")).tag(130.0)
                        Text(text("Large")).tag(180.0)
                    }
                    Toggle(text("Show the window in full size when pointing at its picture"), isOn: $peeks)
                    if everyScreen { Toggle(text("Show only windows on the screen of the Dock"), isOn: $ownScreen) }
                }
            }
            Section(text("Only in this Dock")) {
                Toggle(text("On Every Screen"), isOn: $everyScreen)
                Toggle(isOn: $drives) {
                    Text(text("Show connected drives"))
                    Text(text("A click opens them, a right click ejects them. Hidden ones come back when you switch this off and on again."))
                }
                Toggle(isOn: $clickAgain) {
                    Text(text("Click the app in front to minimize its windows"))
                    Text(text("Another click brings them back. Needs “Control of other apps”."))
                }
                Toggle(isOn: $roundIcons) {
                    Text(text("Give all apps rounded icons"))
                    Text(text("Square icons get round corners, icons of another shape a tile behind them. This mostly concerns games."))
                }
                Toggle(isOn: $ownIcons) {
                    HStack(spacing: 8) { Text(text("Change the icons of apps")); BetaMark() }
                    Text(text("Adds “Change Icon …” to Options in the menu of an app. The app itself stays as it is. Your icons are kept when you switch this off."))
                }
                Toggle(isOn: Binding { system.hidesApple } set: { AppleDockKeeper.isWanted = $0; system.refresh(); Choices.changed() }) {
                    Text(text("Hide Apple’s Dock"))
                    Text(text("It comes back by itself when this Dock is closed or crashes. If it ever stays away, press ⌥⌘D."))
                }
                Toggle(isOn: Binding { system.opensAtLogin } set: { system.setOpensAtLogin($0) }) { Text(text("Open at login")) }
                Toggle(isOn: $menuIcon) {
                    Text(text("Show icon in the menu bar"))
                    Text(text("Without it you get here by opening Cove Dock again, or with a right click on the dividing line in the Dock."))
                }
            }
            if !needsPermission { permissions }
            UpdateSettings()
            Section {
                LabeledContent {
                    Button(text("Set Up …"), action: setUp)
                } label: {
                    Text(text("Set Up Like Apple’s Dock"))
                    Text(text("Takes over the size, position, apps and folders of Apple’s Dock."))
                }
                LabeledContent(text("Version")) { Text(verbatim: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–") }
            }
        }
        .formStyle(.grouped).frame(width: 500, height: height)
        .onChange(of: [tile, largest]) { Choices.changed() }
        .onChange(of: [grows, intoApp, hides, jumps, dots, recent, everyScreen, menuIcon]) { Choices.changed() }
        .onChange(of: side) { Choices.changed() }
        .onChange(of: [ownIcons, roundIcons]) { NotificationCenter.default.post(name: .dockChanged, object: nil) }
        .onChange(of: drives) { if !drives { Choices.hiddenDrives = [] }; Choices.changed() }
        .onAppear { system.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in system.refresh() }
    }

    private var needsPermission: Bool { previews && !(system.seesWindows && system.seesPictures) }

    private var permissions: some View {
        Section(text("Permissions")) {
            permission(text("Control of other apps"), text("For shrunk windows in the Dock, and for the windows in the menu of an app. In Privacy & Security, open “System & App Protection Override”, click the plus and choose Cove Dock."), system.seesWindows) { Windows.ask(); openList("Privacy") }
            permission(text("Screen Recording"), text("For small pictures of shrunk windows. Without it you see the icon of the app."), system.seesPictures) { CGRequestScreenCaptureAccess(); openList("Privacy_ScreenCapture") }
        }
    }

    private func slider(_ title: String, _ value: Binding<Double>, in sizes: ClosedRange<Double> = Choices.sizes) -> some View {
        LabeledContent(title) {
            Slider(value: value, in: sizes) { EmptyView() } minimumValueLabel: { Text(text("Small")).font(.caption) } maximumValueLabel: { Text(text("Large")).font(.caption) }.frame(width: 270)
        }
    }

    /// The order made here would be lost, so it is never replaced without a question.
    private func setUp() {
        let answer = DockActions.alert(text("Set up like Apple’s Dock?"), text("The apps, folders and settings of this Dock are replaced by those of Apple’s Dock."), [text("Cancel"), text("Set Up")])
        if answer == .alertSecondButtonReturn { Choices.copyApple() }
    }

    /// macOS asks only once for each app. After that, only its own list helps.
    private func openList(_ name: String) {
        if let list = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(name)") { NSWorkspace.shared.open(list) }
    }

    private func permission(_ title: String, _ why: String, _ isGiven: Bool, _ ask: @escaping () -> Void) -> some View {
        LabeledContent {
            if isGiven { Label(text("Allowed"), systemImage: "checkmark.circle.fill").foregroundStyle(.green) } else { Button(text("Allow …"), action: ask) }
        } label: {
            Text(title)
            Text(why)
        }
    }
}

/// What macOS knows and this Dock does not store itself.
private final class SystemState: ObservableObject {
    @Published var effect = "genie"
    @Published var hidesApple = false
    @Published var opensAtLogin = false
    @Published var seesWindows = false
    @Published var seesPictures = false

    func refresh() {
        effect = AppleDockKeeper.effect
        hidesApple = AppleDockKeeper.isWanted
        opensAtLogin = SMAppService.mainApp.status == .enabled
        seesWindows = Windows.isAllowed
        seesPictures = Windows.maySeePictures
        Windows.shared.update()
    }

    func setOpensAtLogin(_ isOn: Bool) {
        do { if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { DockActions.alert(text("This could not be changed."), error.localizedDescription, [text("OK")]) }
        // Turned off there once, macOS asks the user to turn it on in the same place.
        if isOn, SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        refresh()
    }
}
