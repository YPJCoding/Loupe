import Foundation
import LoupeCore
import Testing

struct HotKeyBindingTests {
    @Test func displayNameUsesCanonicalGlyphOrder() {
        #expect(HotKeyBinding.defaultClipboard.displayName == "⇧⌘V")
        #expect(HotKeyBinding.defaultLauncher.displayName == "⌥Space")
        #expect(HotKeyBinding.defaultLauncher == HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.option))
        #expect(HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.command).displayName == "⌘Space")
        #expect(HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.control).displayName == "⌃Space")
        let allModifiers = HotKeyBinding(
            keyCode: 8,
            carbonModifiers: HotKeyModifiers.control | HotKeyModifiers.option | HotKeyModifiers.shift | HotKeyModifiers.command
        )
        #expect(allModifiers.displayName == "⌃⌥⇧⌘C")
        #expect(HotKeyBinding(keyCode: 12, carbonModifiers: HotKeyModifiers.command).displayName == "⌘Q")
        #expect(HotKeyBinding(keyCode: 99, carbonModifiers: HotKeyModifiers.option).displayName == "⌥Key 99")
    }

    @Test func invalidReasonsRejectBareKeysAndShiftOnly() {
        #expect(HotKeyBinding(keyCode: 0, carbonModifiers: 0).invalidReason == .bareKey)
        #expect(HotKeyBinding(keyCode: 0, carbonModifiers: HotKeyModifiers.shift).invalidReason == .shiftOnly)
        #expect(HotKeyBinding(keyCode: 9, carbonModifiers: HotKeyModifiers.command).invalidReason == nil)
        #expect(HotKeyBinding(keyCode: 9, carbonModifiers: HotKeyModifiers.option | HotKeyModifiers.shift).invalidReason == nil)
        #expect(HotKeyBinding.defaultClipboard.isRecordable)
        #expect(!HotKeyBinding(keyCode: 9, carbonModifiers: 0).isRecordable)
        #expect(HotKeyBinding(keyCode: 0, carbonModifiers: HotKeyModifiers.shift).hasModifier)
        #expect(!HotKeyBinding(keyCode: 0, carbonModifiers: HotKeyModifiers.shift).hasStrongModifier)
        #expect(HotKeyBinding.defaultClipboard.hasStrongModifier)
    }

    @Test func irrelevantCarbonBitsDoNotAffectValidityOrConflicts() {
        let alphaLock: UInt32 = 0x0400
        let noisy = HotKeyBinding(
            keyCode: 9,
            carbonModifiers: HotKeyModifiers.shift | HotKeyModifiers.command | alphaLock
        )
        #expect(noisy.normalized == HotKeyBinding.defaultClipboard)
        #expect(noisy.conflicts(with: .defaultClipboard))
        #expect(noisy.invalidReason == nil)
        #expect(!HotKeyBinding(keyCode: 8, carbonModifiers: HotKeyModifiers.shift | HotKeyModifiers.command)
            .conflicts(with: .defaultClipboard))
        // A stray non-modifier bit alone must not turn a bare key into a recordable shortcut.
        #expect(HotKeyBinding(keyCode: 9, carbonModifiers: alphaLock).invalidReason == .bareKey)
    }

    @Test func cocoaModifierMaskMapsEveryCarbonBit() {
        #expect(HotKeyBinding.defaultClipboard.cocoaModifierMask == (1 << 20) | (1 << 17))
        #expect(HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.option).cocoaModifierMask == 1 << 19)
        #expect(HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.control).cocoaModifierMask == 1 << 18)
        #expect(HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.command).cocoaModifierMask == 1 << 20)

        let allCocoaBits: UInt = (1 << 20) | (1 << 19) | (1 << 18) | (1 << 17)
        let binding = HotKeyBinding(keyCode: 40, cocoaModifierFlags: allCocoaBits | (1 << 16))
        #expect(binding.carbonModifiers == HotKeyModifiers.command
            | HotKeyModifiers.option
            | HotKeyModifiers.control
            | HotKeyModifiers.shift)
        #expect(binding.keyCode == 40)
        // Round trip through the Cocoa mask.
        #expect(HotKeyBinding(keyCode: binding.keyCode, cocoaModifierFlags: binding.cocoaModifierMask).conflicts(with: binding))
        #expect(HotKeyBinding(keyCode: 40, cocoaModifierFlags: 0).carbonModifiers == 0)
    }

    @Test func codableRoundTripPreservesBinding() throws {
        let binding = HotKeyBinding(keyCode: 40, carbonModifiers: HotKeyModifiers.control | HotKeyModifiers.option)
        let data = try JSONEncoder().encode(binding)
        let decoded = try JSONDecoder().decode(HotKeyBinding.self, from: data)
        #expect(decoded == binding)
    }
}
