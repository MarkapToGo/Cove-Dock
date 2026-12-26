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
            window.center()
            return window
        }()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}

/// The same choices as in Apple's "Desktop & Dock", in the same order, and below them those that only this Dock has.
private struct SettingsView: View {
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
    @StateObject private var system = SystemState()

    var body: some View {
        Form {
            Section(text("Dock")) {
                slider(text("Size"), $tile)
                Toggle(text("Magnification"), isOn: $grows)
                if grows { slider(text("Size under the pointer"), $largest) }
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
            Section(text("Only in this Dock")) {
                Toggle(text("On Every Screen"), isOn: $everyScreen)
                Toggle(isOn: $previews) {
                    Text(text("Show windows when pointing at an app"))
                    Text(text("Needs both permissions below. Without Screen Recording you see icons instead of pictures."))
                }
                if previews {
                    Picker(text("Size of the pictures"), selection: $previewHeight) {
                        Text(text("Titles only")).tag(0.0)
                        Text(text("Small")).tag(100.0)
                        Text(text("Medium")).tag(130.0)
                        Text(text("Large")).tag(180.0)
                    }
                    Toggle(text("Show the window in full size when pointing at its picture"), isOn: $peeks)
                }
                Toggle(isOn: Binding { system.hidesApple } set: { AppleDockKeeper.isWanted = $0; system.refresh() }) {
                    Text(text("Hide Apple’s Dock"))
                    Text(text("It comes back by itself when this Dock is closed or crashes. If it ever stays away, press ⌥⌘D."))
                }
                Toggle(isOn: Binding { system.opensAtLogin } set: { system.setOpensAtLogin($0) }) { Text(text("Open at login")) }
                Button(text("Set Up Like Apple’s Dock")) { Choices.copyApple() }
            }
            Section(text("Permissions")) {
                permission(text("Control of other apps"), text("For shrunk windows in the Dock, and for the windows in the menu of an app. In Privacy & Security, open “Override System & App Protections”, click the plus and choose Cove Dock."), system.seesWindows) { Windows.ask(); openList("Privacy") }
                permission(text("Screen Recording"), text("For small pictures of shrunk windows. Without it you see the icon of the app."), system.seesPictures) { CGRequestScreenCaptureAccess(); openList("Privacy_ScreenCapture") }
            }
        }
        .formStyle(.grouped).frame(width: 520, height: 690)
        .onChange(of: [tile, largest]) { Choices.changed() }
        .onChange(of: [grows, intoApp, hides, jumps, dots, recent, everyScreen]) { Choices.changed() }
        .onChange(of: side) { Choices.changed() }
        .onAppear { system.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in system.refresh() }
    }

    private func slider(_ title: String, _ value: Binding<Double>) -> some View {
        LabeledContent(title) {
            Slider(value: value, in: Choices.sizes) { EmptyView() } minimumValueLabel: { Text(text("Small")).font(.caption) } maximumValueLabel: { Text(text("Large")).font(.caption) }.frame(width: 270)
        }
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
        refresh()
    }
}
