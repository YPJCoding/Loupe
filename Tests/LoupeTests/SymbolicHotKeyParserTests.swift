import Foundation
import LoupeCore
import Testing

struct SymbolicHotKeyParserTests {
    private let commandSpace = HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.command)
    private let optionSpace = HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.option)
    private let controlSpace = HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.control)

    @Test func sparseDefaultsDetectSpotlightAndInputSource() {
        #expect(SymbolicHotKeyParser.hasConflict(for: commandSpace, in: nil) == true)
        #expect(SymbolicHotKeyParser.hasConflict(for: controlSpace, in: nil) == true)
        #expect(SymbolicHotKeyParser.hasConflict(for: optionSpace, in: nil) == false)

        let disabled: [String: Any] = [
            "64": ["enabled": false],
            "60": ["enabled": 0]
        ]
        #expect(SymbolicHotKeyParser.hasConflict(for: commandSpace, in: disabled) == false)
        #expect(SymbolicHotKeyParser.hasConflict(for: controlSpace, in: disabled) == false)

        // Enabled sparse entries without explicit `value` inherit macOS default key bindings.
        let enabledSparse: [String: Any] = [
            "64": ["enabled": true],
            "60": ["enabled": 1]
        ]
        #expect(SymbolicHotKeyParser.hasConflict(for: commandSpace, in: enabledSparse) == true)
        #expect(SymbolicHotKeyParser.hasConflict(for: controlSpace, in: enabledSparse) == true)
    }

    @Test func negativeParametersAndIntegerEnabledFlagsAreParsedCorrectly() {
        let entries: [String: Any] = [
            "64": ["enabled": false],
            "65": [
                "enabled": NSNumber(value: 1),
                "value": [
                    "parameters": [-1, 49, Int(HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.option).cocoaModifierMask)]
                ]
            ]
        ]
        #expect(SymbolicHotKeyParser.hasConflict(for: optionSpace, in: entries) == true)
        #expect(SymbolicHotKeyParser.hasConflict(for: commandSpace, in: entries) == false)
    }

    @Test func ignoresExtraNonModifierFlagsWhenComparing() {
        let extraFlag = Int(HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.command).cocoaModifierMask | 0x0000_0008)
        let entries: [String: Any] = [
            "64": [
                "enabled": true,
                "value": ["parameters": [32, 49, extraFlag]]
            ]
        ]
        #expect(SymbolicHotKeyParser.hasConflict(for: commandSpace, in: entries) == true)
    }

    // MARK: - Arbitrary HotKeyBinding conflict detection

    private func cocoaMask(_ carbonModifiers: UInt32) -> Int {
        Int(HotKeyBinding(keyCode: 0, carbonModifiers: carbonModifiers).cocoaModifierMask)
    }

    @Test func arbitraryBindingConflictsWithEnabledSymbolicEntries() {
        let binding = HotKeyBinding(keyCode: 40, carbonModifiers: HotKeyModifiers.control | HotKeyModifiers.option)
        let params = [0, 40, cocoaMask(HotKeyModifiers.control | HotKeyModifiers.option)]

        let enabled: [String: Any] = ["118": ["enabled": true, "value": ["parameters": params]]]
        #expect(SymbolicHotKeyParser.hasConflict(for: binding, in: enabled))

        let disabled: [String: Any] = ["118": ["enabled": false, "value": ["parameters": params]]]
        #expect(!SymbolicHotKeyParser.hasConflict(for: binding, in: disabled))

        let integerEnabled: [String: Any] = ["118": ["enabled": NSNumber(value: 1), "value": ["parameters": params]]]
        #expect(SymbolicHotKeyParser.hasConflict(for: binding, in: integerEnabled))

        // Same modifiers, different key.
        let otherKey = HotKeyBinding(keyCode: 41, carbonModifiers: HotKeyModifiers.control | HotKeyModifiers.option)
        #expect(!SymbolicHotKeyParser.hasConflict(for: otherKey, in: enabled))

        // Same key, different modifiers.
        let otherModifiers = HotKeyBinding(keyCode: 40, carbonModifiers: HotKeyModifiers.control)
        #expect(!SymbolicHotKeyParser.hasConflict(for: otherModifiers, in: enabled))

        // Extra non-modifier Cocoa flags on the recorded binding are ignored, matching the
        // generic binding comparison behaviour.
        let noisyEntries: [String: Any] = [
            "118": ["enabled": true, "value": ["parameters": [0, 40, cocoaMask(HotKeyModifiers.control | HotKeyModifiers.option) | 0x8]]]
        ]
        let alphaLock: UInt32 = 0x0400
        let noisyBinding = HotKeyBinding(
            keyCode: 40,
            carbonModifiers: HotKeyModifiers.control | HotKeyModifiers.option | alphaLock
        )
        #expect(SymbolicHotKeyParser.hasConflict(for: noisyBinding, in: noisyEntries))
    }

    @Test func clipboardDefaultDoesNotCollideWithSystemDefaults() {
        #expect(!SymbolicHotKeyParser.hasConflict(for: .defaultClipboard, in: nil))
        let common: [String: Any] = [
            "64": ["enabled": true, "value": ["parameters": [32, 49, cocoaMask(HotKeyModifiers.command)]]],
            "60": ["enabled": true, "value": ["parameters": [32, 49, cocoaMask(HotKeyModifiers.control)]]],
            "37": ["enabled": true, "value": ["parameters": [32, 37, cocoaMask(HotKeyModifiers.command)]]]
        ]
        #expect(!SymbolicHotKeyParser.hasConflict(for: .defaultClipboard, in: common))
    }

    @Test func spaceBindingsCollideWithDefaultEnabledSystemShortcutsUnlessDisabledOrRebound() {
        let commandSpace = HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.command)
        let commandOptionSpace = HotKeyBinding(
            keyCode: 49,
            carbonModifiers: HotKeyModifiers.command | HotKeyModifiers.option
        )
        let controlSpace = HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.control)
        let controlOptionSpace = HotKeyBinding(
            keyCode: 49,
            carbonModifiers: HotKeyModifiers.control | HotKeyModifiers.option
        )
        let optionSpace = HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.option)

        #expect(SymbolicHotKeyParser.hasConflict(for: commandSpace, in: nil))          // Spotlight (64)
        #expect(SymbolicHotKeyParser.hasConflict(for: commandOptionSpace, in: nil))    // Finder search (65)
        #expect(SymbolicHotKeyParser.hasConflict(for: controlSpace, in: nil))          // Previous input source (60)
        #expect(SymbolicHotKeyParser.hasConflict(for: controlOptionSpace, in: nil))    // Next input source (61)
        #expect(!SymbolicHotKeyParser.hasConflict(for: optionSpace, in: nil))

        let allDisabled: [String: Any] = [
            "64": ["enabled": false],
            "65": ["enabled": NSNumber(value: 0)],
            "60": ["enabled": false],
            "61": ["enabled": false]
        ]
        #expect(!SymbolicHotKeyParser.hasConflict(for: commandSpace, in: allDisabled))
        #expect(!SymbolicHotKeyParser.hasConflict(for: commandOptionSpace, in: allDisabled))
        #expect(!SymbolicHotKeyParser.hasConflict(for: controlSpace, in: allDisabled))
        #expect(!SymbolicHotKeyParser.hasConflict(for: controlOptionSpace, in: allDisabled))

        // Spotlight rebound to ⌃⌥Space frees ⌘Space and occupies ⌃⌥Space instead.
        let rebound: [String: Any] = [
            "64": [
                "enabled": true,
                "value": ["parameters": [32, 49, cocoaMask(HotKeyModifiers.control | HotKeyModifiers.option)]]
            ]
        ]
        #expect(!SymbolicHotKeyParser.hasConflict(for: commandSpace, in: rebound))
        #expect(SymbolicHotKeyParser.hasConflict(for: controlOptionSpace, in: rebound))

        // Without the sparse-default assumption only explicit entries count.
        #expect(!SymbolicHotKeyParser.hasConflict(for: optionSpace, in: nil, assumeSystemDefaults: false))
        #expect(!SymbolicHotKeyParser.hasConflict(for: commandSpace, in: [:], assumeSystemDefaults: false))
    }
}
