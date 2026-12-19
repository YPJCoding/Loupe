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
    }

    private let defaults: UserDefaults
    private var cachedScanDirectories: [String] = []

    public var hotKeyPreset: HotKeyPreset {
        get { defaults.string(forKey: Key.hotKeyPreset).flatMap(HotKeyPreset.init(rawValue:)) ?? .defaultPreset }
        set { defaults.set(newValue.rawValue, forKey: Key.hotKeyPreset) }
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

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.hotKeyPreset: HotKeyPreset.defaultPreset.rawValue,
            Key.switchToEnglishOnOpen: true,
            Key.showStatusBarIcon: true,
            Key.scanDirectories: ScanDirectory.defaults,
            Key.centerXRatio: Double(LauncherPosition.defaultPosition.centerXRatio),
            Key.topYRatio: Double(LauncherPosition.defaultPosition.topYRatio)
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
