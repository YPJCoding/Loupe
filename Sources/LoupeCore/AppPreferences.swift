import CoreGraphics
import Foundation

@MainActor
public final class AppPreferences {
    private enum Key {
        static let hotKeyPreset = "hotKeyPreset"
        static let switchToEnglishOnOpen = "switchToEnglishOnOpen"
        static let showStatusBarIcon = "showStatusBarIcon"
        static let scanDirectories = "scanDirectories"
        static let launchCounts = "launchCounts"
        static let centerXRatio = "centerXRatio"
        static let topYRatio = "topYRatio"
        static let clipboardEnabled = "clipboardEnabled"
        static let clipboardHotKey = "clipboardHotKey"
        static let clipboardHotKeyCleared = "clipboardHotKeyCleared"
        static let launcherHotKey = "launcherHotKey"
        static let launcherHotKeyCleared = "launcherHotKeyCleared"
    }

    private let defaults: UserDefaults
    private var cachedScanDirectories: [String] = []

    /// Custom launcher (app search) hot key, symmetric to ``clipboardHotKey``. Defaults to
    /// `⌥Space` when never configured; `nil` after the user explicitly clears it (distinct
    /// from "unset").
    ///
    /// Migration: when `"launcherHotKey"` was never stored and the shortcut was not explicitly
    /// cleared, the legacy `"hotKeyPreset"` string is mapped onto the equivalent binding
    /// (`commandSpace`/`cmdSpace` → `⌘Space`, `optionSpace`/`optSpace` → `⌥Space`,
    /// `controlSpace`/`ctrlSpace` → `⌃Space`, `optReturn` → `⌥Return`); anything else falls
    /// back to ``HotKeyBinding/defaultLauncher``.
    public var launcherHotKey: HotKeyBinding? {
        get {
            if defaults.bool(forKey: Key.launcherHotKeyCleared) { return nil }
            if let data = defaults.data(forKey: Key.launcherHotKey),
               let binding = try? JSONDecoder().decode(HotKeyBinding.self, from: data) {
                return binding
            }
            return Self.migratedLauncherHotKey(fromLegacyPreset: defaults.string(forKey: Key.hotKeyPreset))
                ?? .defaultLauncher
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Key.launcherHotKey)
                defaults.set(false, forKey: Key.launcherHotKeyCleared)
            } else {
                defaults.removeObject(forKey: Key.launcherHotKey)
                defaults.set(true, forKey: Key.launcherHotKeyCleared)
            }
        }
    }

    /// Maps a legacy `hotKeyPreset` raw value onto its equivalent binding.
    static func migratedLauncherHotKey(fromLegacyPreset rawValue: String?) -> HotKeyBinding? {
        switch rawValue {
        case "commandSpace", "cmdSpace":
            HotKeyBinding(keyCode: HotKeyBinding.spaceKeyCode, carbonModifiers: HotKeyModifiers.command)
        case "optionSpace", "optSpace":
            .defaultLauncher
        case "controlSpace", "ctrlSpace":
            HotKeyBinding(keyCode: HotKeyBinding.spaceKeyCode, carbonModifiers: HotKeyModifiers.control)
        case "optReturn", "optionReturn":
            HotKeyBinding(keyCode: HotKeyBinding.returnKeyCode, carbonModifiers: HotKeyModifiers.option)
        default:
            nil
        }
    }

    public var switchToEnglishOnOpen: Bool {
        get { defaults.bool(forKey: Key.switchToEnglishOnOpen) }
        set { defaults.set(newValue, forKey: Key.switchToEnglishOnOpen) }
    }

    public var showStatusBarIcon: Bool {
        get { defaults.bool(forKey: Key.showStatusBarIcon) }
        set { defaults.set(newValue, forKey: Key.showStatusBarIcon) }
    }

    public var scanDirectories: [String] {
        get { cachedScanDirectories }
        set {
            let sanitized = ScanDirectory.deduplicate(newValue)
            cachedScanDirectories = sanitized
            defaults.set(sanitized, forKey: Key.scanDirectories)
        }
    }

    public var launcherPosition: LauncherPosition {
        get {
            let x = finiteCGFloat(forKey: Key.centerXRatio) ?? LauncherPosition.defaultPosition.centerXRatio
            let y = finiteCGFloat(forKey: Key.topYRatio) ?? LauncherPosition.defaultPosition.topYRatio
            return LauncherPosition(centerXRatio: x, topYRatio: y)
        }
        set {
            defaults.set(Double(newValue.centerXRatio), forKey: Key.centerXRatio)
            defaults.set(Double(newValue.topYRatio), forKey: Key.topYRatio)
        }
    }

    public private(set) var launchCounts: [String: Int] {
        didSet { defaults.set(launchCounts, forKey: Key.launchCounts) }
    }

    // MARK: - Clipboard preferences

    /// Master switch. Default `false` (feature off until explicitly enabled).
    public var clipboardEnabled: Bool {
        get { defaults.bool(forKey: Key.clipboardEnabled) }
        set { defaults.set(newValue, forKey: Key.clipboardEnabled) }
    }

    /// Custom clipboard hot key. Defaults to `⇧⌘V` when never configured; `nil` after the
    /// user explicitly clears it (distinct from "unset").
    public var clipboardHotKey: HotKeyBinding? {
        get {
            if defaults.bool(forKey: Key.clipboardHotKeyCleared) { return nil }
            guard let data = defaults.data(forKey: Key.clipboardHotKey),
                  let binding = try? JSONDecoder().decode(HotKeyBinding.self, from: data) else {
                return .defaultClipboard
            }
            return binding
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Key.clipboardHotKey)
                defaults.set(false, forKey: Key.clipboardHotKeyCleared)
            } else {
                defaults.removeObject(forKey: Key.clipboardHotKey)
                defaults.set(true, forKey: Key.clipboardHotKeyCleared)
            }
        }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.launcherHotKeyCleared: false,
            Key.switchToEnglishOnOpen: true,
            Key.showStatusBarIcon: true,
            Key.scanDirectories: ScanDirectory.defaults,
            Key.centerXRatio: Double(LauncherPosition.defaultPosition.centerXRatio),
            Key.topYRatio: Double(LauncherPosition.defaultPosition.topYRatio),
            Key.clipboardEnabled: false,
            Key.clipboardHotKeyCleared: false
        ])
        launchCounts = Self.loadSanitizedLaunchCounts(from: defaults)
        if let stored = defaults.stringArray(forKey: Key.scanDirectories) {
            cachedScanDirectories = ScanDirectory.deduplicate(stored)
        } else {
            cachedScanDirectories = ScanDirectory.defaults
        }
    }

    public func recordLaunch(at path: String) {
        guard !path.isEmpty else { return }
        let count = launchCounts[path, default: 0]
        if count < Int.max { launchCounts[path] = count + 1 }
    }

    public func pruneLaunchCounts(keeping validPaths: Set<String>) {
        let filtered = launchCounts.filter { validPaths.contains($0.key) }
        if filtered.count != launchCounts.count {
            launchCounts = filtered
        }
    }

    private func finiteCGFloat(forKey key: String) -> CGFloat? {
        guard let number = defaults.object(forKey: key) as? NSNumber else { return nil }
        // Exclude booleans bridged as NSNumber (`CFBooleanGetTypeID`).
        guard CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let value = number.doubleValue
        return value.isFinite ? CGFloat(value) : nil
    }

    private static func loadSanitizedLaunchCounts(from defaults: UserDefaults) -> [String: Int] {
        guard let raw = defaults.dictionary(forKey: Key.launchCounts) else { return [:] }
        var cleaned: [String: Int] = [:]
        cleaned.reserveCapacity(raw.count)
        for (key, value) in raw where !key.isEmpty {
            if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
                let doubleValue = number.doubleValue
                if doubleValue.isFinite, doubleValue >= 1, doubleValue < Double(Int.max) {
                    cleaned[key] = Int(doubleValue)
                }
            }
        }
        return cleaned
    }
}
