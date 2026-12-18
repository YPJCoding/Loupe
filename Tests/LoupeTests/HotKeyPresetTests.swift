import Carbon
import Foundation
import LoupeCore
import Testing

struct HotKeyPresetTests {
    @Test func presetsUseSpaceAndTheirRespectiveCarbonModifiers() {
        #expect(HotKeyPreset.allCases == [.commandSpace, .optionSpace, .controlSpace])
        #expect(HotKeyPreset.allCases.map(\.keyCode) == [49, 49, 49])
        #expect(HotKeyPreset.allCases.map(\.stableID) == [1, 2, 3])
        #expect(HotKeyPreset.allCases.map(\.modifiers) == [UInt32(cmdKey), UInt32(optionKey), UInt32(controlKey)])
    }

    @Test func persistedRawValuesAreStable() {
        #expect(HotKeyPreset.commandSpace.rawValue == "commandSpace")
        #expect(HotKeyPreset.optionSpace.rawValue == "optionSpace")
        #expect(HotKeyPreset.controlSpace.rawValue == "controlSpace")
        #expect(HotKeyPreset.defaultPreset == .optionSpace)
        for preset in HotKeyPreset.allCases {
            #expect(HotKeyPreset(rawValue: preset.rawValue) == preset)
        }
    }

    @Test func labelsAndConflictHintsAreNonEmpty() {
        #expect(HotKeyPreset.allCases.map(\.displayName) == ["⌘ Space", "⌥ Space", "⌃ Space"])
        for preset in HotKeyPreset.allCases {
            #expect(!preset.conflictHint.isEmpty)
        }
    }

    @Test func codableRoundTrip() throws {
        let encoded = try JSONEncoder().encode(HotKeyPreset.commandSpace)
        let decoded = try JSONDecoder().decode(HotKeyPreset.self, from: encoded)
        #expect(decoded == .commandSpace)
    }
}
