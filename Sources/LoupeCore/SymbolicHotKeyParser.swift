import Foundation

public enum SymbolicHotKeyParser {
    /// Relevant Cocoa modifier bits (`control | option | shift | command`).
    private static let modifierComparisonMask: UInt = (1 << 17) | (1 << 18) | (1 << 19) | (1 << 20)

    /// macOS system symbolic shortcuts that are **enabled by default** even though they have no
    /// explicit entry in the sparse `com.apple.symbolichotkeys` defaults:
    /// Spotlight (`64`, ⌘Space), Finder search window (`65`, ⌘⌥Space),
    /// previous input source (`60`, ⌃Space) and next input source (`61`, ⌃⌥Space).
    private static let defaultEnabledBindings: [(id: String, binding: HotKeyBinding)] = [
        ("64", HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.command)),
        ("65", HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.command | HotKeyModifiers.option)),
        ("60", HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.control)),
        ("61", HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.control | HotKeyModifiers.option))
    ]

    /// Returns whether any enabled system symbolic shortcut conflicts with an arbitrary
    /// ``HotKeyBinding`` (`keyCode` + Carbon modifier bitmask), e.g. a recordable clipboard shortcut.
    ///
    /// - Explicit entries with `value.parameters` are compared key code + Cocoa modifier mask.
    /// - When `assumeSystemDefaults` is `true`, the macOS default-enabled symbolic shortcuts
    ///   (Spotlight, Finder search, previous/next input source) are also treated as active unless
    ///   `entries` disables them or rebinds their `value.parameters`.
    public static func hasConflict(
        for binding: HotKeyBinding,
        in entries: [String: Any]?,
        assumeSystemDefaults: Bool = true
    ) -> Bool {
        let target = binding.normalized
        let targetModifiers = target.cocoaModifierMask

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
                if UInt32(keyCode) == target.keyCode && maskedModifiers == targetModifiers {
                    return true
                }
            }
        }

        guard assumeSystemDefaults else { return false }
        for item in defaultEnabledBindings where item.binding.conflicts(with: target) {
            if defaultEntryConflicts(id: item.id, in: entries) {
                return true
            }
        }
        return false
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
