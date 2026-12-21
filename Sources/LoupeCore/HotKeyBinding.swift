import Foundation

/// A generic, codable keyboard shortcut binding.
///
/// Stored as a virtual `keyCode` plus a Carbon modifier bitmask so it maps directly
/// onto `RegisterEventHotKey` in the system layer without pulling Carbon into
/// `LoupeCore`. This is the persisted representation for both the launcher and the
/// clipboard hot keys.
public struct HotKeyBinding: Codable, Equatable, Hashable, Sendable {
    /// Virtual key code (e.g. `kVK_ANSI_V` == 9). Framework-free `UInt32`.
    public var keyCode: UInt32
    /// Carbon modifier bitmask (`cmdKey`/`shiftKey`/`optionKey`/`controlKey`).
    public var carbonModifiers: UInt32

    public init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }
}

/// Carbon modifier bitmasks kept framework-free so `LoupeCore` does not depend on Carbon.
public enum HotKeyModifiers {
    public static let command: UInt32 = 0x0100
    public static let shift: UInt32 = 0x0200
    public static let option: UInt32 = 0x0800
    public static let control: UInt32 = 0x1000
}

public extension HotKeyBinding {
    /// `kVK_ANSI_V` — the virtual key code for the "V" key.
    static let ansiVKeyCode: UInt32 = 9

    /// `kVK_Space` — the virtual key code for the Space key.
    static let spaceKeyCode: UInt32 = 49

    /// `kVK_Return` — the virtual key code for the Return key.
    static let returnKeyCode: UInt32 = 36

    /// The four real Carbon modifier bits. Everything else (e.g. `alphaLock` / `0x0400`) is ignored.
    static let supportedModifiers: UInt32 = HotKeyModifiers.command
        | HotKeyModifiers.shift
        | HotKeyModifiers.option
        | HotKeyModifiers.control

    /// Default clipboard shortcut: `⇧⌘V`.
    static let defaultClipboard = HotKeyBinding(
        keyCode: ansiVKeyCode,
        carbonModifiers: HotKeyModifiers.shift | HotKeyModifiers.command
    )

    /// Default launcher shortcut: `⌥Space` (the former default preset).
    static let defaultLauncher = HotKeyBinding(
        keyCode: spaceKeyCode,
        carbonModifiers: HotKeyModifiers.option
    )

    /// Why a recorded shortcut cannot be used as a global hot key.
    enum InvalidReason: Equatable, Sendable {
        /// 裸键 — no modifier at all: would swallow ordinary typing.
        case bareKey
        /// 仅 ⇧ — a single Shift modifier: still intercepts normal capital letters.
        case shiftOnly
    }

    /// `true` when the binding has at least one real modifier (not a bare key).
    var hasModifier: Bool {
        carbonModifiers & Self.supportedModifiers != 0
    }

    /// `true` when the binding carries at least one "strong" modifier (`⌘` / `⌥` / `⌃`).
    var hasStrongModifier: Bool {
        carbonModifiers & (HotKeyModifiers.command | HotKeyModifiers.option | HotKeyModifiers.control) != 0
    }

    /// The same binding with every non-modifier Carbon bit stripped.
    var normalized: HotKeyBinding {
        HotKeyBinding(keyCode: keyCode, carbonModifiers: carbonModifiers & Self.supportedModifiers)
    }

    /// `nil` when the combination is recordable; otherwise why it must be rejected.
    var invalidReason: InvalidReason? {
        let modifiers = carbonModifiers & Self.supportedModifiers
        if modifiers == 0 { return .bareKey }
        if modifiers == HotKeyModifiers.shift { return .shiftOnly }
        return nil
    }

    /// `true` when the combination can be used as a global hot key.
    var isRecordable: Bool { invalidReason == nil }

    /// `true` when both bindings describe the same key + real modifiers
    /// (extra Carbon bits such as `alphaLock` are ignored).
    func conflicts(with other: HotKeyBinding) -> Bool {
        keyCode == other.keyCode && normalized.carbonModifiers == other.normalized.carbonModifiers
    }

    /// Cocoa `NSEvent.ModifierFlags.rawValue` mask matching this binding's Carbon modifiers
    /// (`command = 1 << 20`, `shift = 1 << 17`, `option = 1 << 19`, `control = 1 << 18`).
    var cocoaModifierMask: UInt {
        var mask: UInt = 0
        if carbonModifiers & HotKeyModifiers.command != 0 { mask |= 1 << 20 }
        if carbonModifiers & HotKeyModifiers.shift != 0 { mask |= 1 << 17 }
        if carbonModifiers & HotKeyModifiers.option != 0 { mask |= 1 << 19 }
        if carbonModifiers & HotKeyModifiers.control != 0 { mask |= 1 << 18 }
        return mask
    }

    /// Builds a binding from a Cocoa `NSEvent.ModifierFlags.rawValue` (only the four real
    /// modifier bits are converted).
    init(keyCode: UInt32, cocoaModifierFlags: UInt) {
        var modifiers: UInt32 = 0
        if cocoaModifierFlags & (1 << 20) != 0 { modifiers |= HotKeyModifiers.command }
        if cocoaModifierFlags & (1 << 17) != 0 { modifiers |= HotKeyModifiers.shift }
        if cocoaModifierFlags & (1 << 19) != 0 { modifiers |= HotKeyModifiers.option }
        if cocoaModifierFlags & (1 << 18) != 0 { modifiers |= HotKeyModifiers.control }
        self.init(keyCode: keyCode, carbonModifiers: modifiers)
    }

    /// Human-readable representation, e.g. `⇧⌘V`. Used by the shortcut recorder and status UI.
    var displayName: String {
        var result = ""
        if carbonModifiers & HotKeyModifiers.control != 0 { result += "⌃" }
        if carbonModifiers & HotKeyModifiers.option != 0 { result += "⌥" }
        if carbonModifiers & HotKeyModifiers.shift != 0 { result += "⇧" }
        if carbonModifiers & HotKeyModifiers.command != 0 { result += "⌘" }
        result += Self.keyDisplayName(for: keyCode)
        return result
    }

    /// ANSI key-code → glyph table (covers letters, digits, space and common punctuation).
    static func keyDisplayName(for keyCode: UInt32) -> String {
        ansiKeyNames[keyCode] ?? "Key \(keyCode)"
    }

    private static let ansiKeyNames: [UInt32: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
        27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
        36: "Return", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/",
        45: "N", 46: "M", 47: ".", 48: "Tab", 49: "Space", 50: "`", 51: "Delete", 53: "Esc"
    ]
}

