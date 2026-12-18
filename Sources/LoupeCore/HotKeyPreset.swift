import Foundation

public enum HotKeyPreset: String, CaseIterable, Codable, Sendable {
    case commandSpace
    case optionSpace
    case controlSpace

    public static let defaultPreset: Self = .optionSpace

    /// Stable registration identifier independent of `allCases` ordering.
    public var stableID: UInt32 {
        switch self {
        case .commandSpace: 1
        case .optionSpace: 2
        case .controlSpace: 3
        }
    }

    /// Virtual key code for Space (`kVK_Space` = 49).
    public var keyCode: UInt32 { 49 }

    /// Carbon modifier bitmask values (`cmdKey = 0x0100`, `optionKey = 0x0800`, `controlKey = 0x1000`)
    /// kept framework-free so `LoupeCore` does not depend on Carbon.
    public var modifiers: UInt32 {
        switch self {
        case .commandSpace: 0x0100
        case .optionSpace: 0x0800
        case .controlSpace: 0x1000
        }
    }

    /// Cocoa `NSEvent.ModifierFlags` raw bitmask (`command = 1<<20`, `option = 1<<19`, `control = 1<<18`).
    public var cocoaModifierMask: UInt {
        switch self {
        case .commandSpace: 1 << 20
        case .optionSpace: 1 << 19
        case .controlSpace: 1 << 18
        }
    }

    public var displayName: String {
        switch self {
        case .commandSpace: "⌘ Space"
        case .optionSpace: "⌥ Space"
        case .controlSpace: "⌃ Space"
        }
    }

    public var conflictHint: String {
        conflictHint(in: .current)
    }

    public func conflictHint(in language: AppLanguage) -> String {
        switch self {
        case .commandSpace:
            L10n.HotKey.conflictSpotlight(in: language)
        case .optionSpace:
            L10n.HotKey.conflictOptionSpace(in: language)
        case .controlSpace:
            L10n.HotKey.conflictInputSource(in: language)
        }
    }
}
