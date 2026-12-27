import AppKit
import Carbon.HIToolbox

/// ⌃F3, or what the user chose for it in the settings of macOS, moves the keyboard to the Dock.
/// While Apple's Dock is hidden, this one answers to it. Afterwards Apple's gets it back.
enum DockKey {
    static var onPress: () -> Void = {}

    private static let number: Int32 = 8, took = "TookDockKey"
    private static let light = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static func function<T>(_ name: String, _ type: T.Type) -> T? { dlsym(light, name).map { unsafeBitCast($0, to: T.self) } }
    private static let isOn = function("SLSIsSymbolicHotKeyEnabled", (@convention(c) (Int32) -> Bool).self)
    private static let turn = function("SLSSetSymbolicHotKeyEnabled", (@convention(c) (Int32, Bool) -> Int32).self)
    private static let value = function("SLSGetSymbolicHotKeyValue", (@convention(c) (Int32, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt64>) -> Int32).self)
    private static var key: EventHotKeyRef?, handler: EventHandlerRef?

    /// The key and its modifiers, as macOS has them.
    static var current: (code: UInt16, keys: NSEvent.ModifierFlags)? {
        var letter: UInt16 = 0, code: UInt16 = 0, keys: UInt64 = 0
        guard let value, value(number, &letter, &code, &keys) == 0, code != 0xffff else { return nil }
        return (code, NSEvent.ModifierFlags(rawValue: UInt(keys)))
    }

    static func take() {
        // Turned off by the user: then this Dock doesn't answer either. After a crash it is still off because of this Dock.
        guard key == nil, let isOn, let turn, isOn(number) || UserDefaults.standard.bool(forKey: took), let current else { return }
        if handler == nil {
            var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetEventDispatcherTarget(), { _, _, _ in MainActor.assumeIsolated { DockKey.onPress() }; return noErr }, 1, &kind, nil, &handler)
        }
        let pairs: [(NSEvent.ModifierFlags, Int)] = [(.control, controlKey), (.option, optionKey), (.command, cmdKey), (.shift, shiftKey)]
        let keys = pairs.reduce(0) { current.keys.contains($1.0) ? $0 | $1.1 : $0 }
        UserDefaults.standard.set(true, forKey: took)
        UserDefaults.standard.synchronize()
        _ = turn(number, false)
        let result = RegisterEventHotKey(UInt32(current.code), UInt32(keys), EventHotKeyID(signature: 0x436F_7665, id: 1), GetEventDispatcherTarget(), 0, &key)
        if result != noErr { giveBack() }
    }

    static func giveBack() {
        if let key { UnregisterEventHotKey(key) }
        key = nil
        guard UserDefaults.standard.bool(forKey: took) else { return }
        // Unless the user has turned it off in the meantime.
        let all = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString) as? [String: Any]
        let isWanted = ((all?["\(number)"] as? [String: Any])?["enabled"] as? NSNumber)?.boolValue ?? true
        if isWanted { _ = turn?(number, true) }
        UserDefaults.standard.removeObject(forKey: took)
        UserDefaults.standard.synchronize()
    }
}
