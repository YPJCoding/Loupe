import Foundation

public enum SymbolicHotKeyParser {
    /// Relevant Cocoa modifier bits (`control | option | shift | command`).
    private static let modifierComparisonMask: UInt = (1 << 17) | (1 << 18) | (1 << 19) | (1 << 20)

    /// Inspects the `AppleSymbolicHotKeys` dictionary from `com.apple.symbolichotkeys`
    /// and returns whether any enabled system shortcut conflicts with `preset`.
    ///
    /// Handles sparse macOS defaults: if the dictionary exists (or is nil on a fresh account),
    /// Spotlight (`"64"`, ⌘Space) and previous input source (`"60"`, ⌃Space) are enabled by default
    /// unless explicitly disabled in `entries`.
    public static func hasConflict(
        for preset: HotKeyPreset,
        in entries: [String: Any]?,
        assumeSystemDefaults: Bool = true
    ) -> Bool {
        let targetKeyCode = Int(preset.keyCode)
        let targetModifiers = preset.cocoaModifierMask & modifierComparisonMask

        if let entries {
            for (_, rawEntry) in entries {
                guard let entry = rawEntry as? [String: Any],
                      isEnabled(entry["enabled"]),
                      let value = entry["value"] as? [String: Any],
                      let params = parseParameters(value["parameters"]),
                      params.count >= 3 else {
                    continue
                }
                let keyCode = params[1]
                let rawModifiers = params[2]
                guard keyCode >= 0, rawModifiers >= 0 else { continue }
                let maskedModifiers = UInt(rawModifiers) & modifierComparisonMask
                if keyCode == targetKeyCode && maskedModifiers == targetModifiers {
                    return true
                }
            }
        }

        guard assumeSystemDefaults else { return false }
        switch preset {
        case .commandSpace:
            // Spotlight search (ID 64) defaults to enabled on macOS unless explicitly disabled or rebound.
            return defaultEntryConflicts(id: "64", in: entries)
        case .controlSpace:
            // Select previous input source (ID 60) defaults to enabled on macOS unless explicitly disabled or rebound.
            return defaultEntryConflicts(id: "60", in: entries)
        case .optionSpace:
            return false
        }
    }

    /// Returns true if a default system shortcut ID is absent (enabled by default) or explicitly
    /// enabled without custom `value.parameters` (inherits macOS default key binding).
    private static func defaultEntryConflicts(id: String, in entries: [String: Any]?) -> Bool {
        guard let rawEntry = entries?[id] else { return true }
        guard let entry = rawEntry as? [String: Any] else { return false }
        guard isEnabled(entry["enabled"]) else { return false }
        if let value = entry["value"] as? [String: Any],
           let params = parseParameters(value["parameters"]),
           params.count >= 3 {
            // Rebound to explicit parameters already inspected in the main loop above.
            return false
        }
        return true
    }

    private static func isEnabled(_ raw: Any?) -> Bool {
        if let bool = raw as? Bool { return bool }
        if let number = raw as? NSNumber { return number.intValue != 0 }
        return false
    }

    private static func parseParameters(_ raw: Any?) -> [Int]? {
        if let ints = raw as? [Int] { return ints }
        guard let array = raw as? [Any] else { return nil }
        var result: [Int] = []
        result.reserveCapacity(array.count)
        for item in array {
            if let number = item as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
                result.append(number.intValue)
            } else {
                return nil
            }
        }
        return result
    }
}
