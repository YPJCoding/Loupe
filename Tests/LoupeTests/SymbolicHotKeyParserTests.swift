import Foundation
import LoupeCore
import Testing

struct SymbolicHotKeyParserTests {
    @Test func sparseDefaultsDetectSpotlightAndInputSource() {
        #expect(SymbolicHotKeyParser.hasConflict(for: .commandSpace, in: nil) == true)
        #expect(SymbolicHotKeyParser.hasConflict(for: .controlSpace, in: nil) == true)
        #expect(SymbolicHotKeyParser.hasConflict(for: .optionSpace, in: nil) == false)

        let disabled: [String: Any] = [
            "64": ["enabled": false],
            "60": ["enabled": 0]
        ]
        #expect(SymbolicHotKeyParser.hasConflict(for: .commandSpace, in: disabled) == false)
        #expect(SymbolicHotKeyParser.hasConflict(for: .controlSpace, in: disabled) == false)

        // Enabled sparse entries without explicit `value` inherit macOS default key bindings.
        let enabledSparse: [String: Any] = [
            "64": ["enabled": true],
            "60": ["enabled": 1]
        ]
        #expect(SymbolicHotKeyParser.hasConflict(for: .commandSpace, in: enabledSparse) == true)
        #expect(SymbolicHotKeyParser.hasConflict(for: .controlSpace, in: enabledSparse) == true)
    }

    @Test func negativeParametersAndIntegerEnabledFlagsAreParsedCorrectly() {
        let entries: [String: Any] = [
            "64": ["enabled": false],
            "65": [
                "enabled": NSNumber(value: 1),
                "value": [
                    "parameters": [-1, 49, Int(HotKeyPreset.optionSpace.cocoaModifierMask)]
                ]
            ]
        ]
        #expect(SymbolicHotKeyParser.hasConflict(for: .optionSpace, in: entries) == true)
        #expect(SymbolicHotKeyParser.hasConflict(for: .commandSpace, in: entries) == false)
    }

    @Test func ignoresExtraNonModifierFlagsWhenComparing() {
        let extraFlag = Int(HotKeyPreset.commandSpace.cocoaModifierMask | 0x0000_0008)
        let entries: [String: Any] = [
            "64": [
                "enabled": true,
                "value": ["parameters": [32, 49, extraFlag]]
            ]
        ]
        #expect(SymbolicHotKeyParser.hasConflict(for: .commandSpace, in: entries) == true)
    }
}
