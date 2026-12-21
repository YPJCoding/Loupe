import Foundation
import LoupeCore
import Testing

@MainActor
struct ClipboardPreferencesTests {
    private func makeDefaults() -> (UserDefaults, String) {
        let suite = "loupe.clipboard.preferences.\(UUID().uuidString)"
        return (UserDefaults(suiteName: suite)!, suite)
    }

    @Test func clipboardDefaultsAreOffByDefault() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = AppPreferences(defaults: defaults)
        #expect(prefs.clipboardEnabled == false)
        #expect(prefs.clipboardHotKey == .defaultClipboard)
        #expect(prefs.clipboardHotKey?.keyCode == UInt32(9))
        #expect(prefs.clipboardHotKey == HotKeyBinding(keyCode: 9, carbonModifiers: HotKeyModifiers.shift | HotKeyModifiers.command))
    }

    @Test func clipboardHotKeyRoundTrips() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = AppPreferences(defaults: defaults)
        let custom = HotKeyBinding(keyCode: 8, carbonModifiers: HotKeyModifiers.option)
        prefs.clipboardHotKey = custom
        #expect(prefs.clipboardHotKey == custom)
    }

    /// The simplified feature only ever persists the master switch and the hot key: pause,
    /// history limit, plain-text paste and auto-paste are no longer preferences at all.
    @Test func clipboardOnlyPersistsToggleAndHotKey() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = AppPreferences(defaults: defaults)
        prefs.clipboardEnabled = true
        prefs.clipboardHotKey = HotKeyBinding(keyCode: 8, carbonModifiers: HotKeyModifiers.option)

        let stored = Set(defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("clipboard") })
        #expect(stored.contains("clipboardEnabled"))
        for removed in ["clipboardPaused", "clipboardHistoryLimit", "clipboardPlainTextPaste", "clipboardAutoPaste"] {
            #expect(!stored.contains(removed))
        }
    }

    @Test func defaultLauncherIsOptionSpace() {
        #expect(HotKeyBinding.defaultLauncher == HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.option))
        #expect(HotKeyBinding.defaultClipboard.hasModifier)
    }

    @Test func clearedHotKeyStaysNilInsteadOfFallingBackToDefault() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = AppPreferences(defaults: defaults)
        #expect(prefs.clipboardHotKey == .defaultClipboard) // unset -> default

        prefs.clipboardHotKey = nil // explicit "clear"
        #expect(prefs.clipboardHotKey == nil)

        // Persisted: a fresh instance still sees the cleared state (no silent fallback).
        let reloaded = AppPreferences(defaults: defaults)
        #expect(reloaded.clipboardHotKey == nil)

        // Setting a binding again clears the sentinel.
        reloaded.clipboardHotKey = HotKeyBinding(keyCode: 8, carbonModifiers: HotKeyModifiers.option)
        #expect(reloaded.clipboardHotKey == HotKeyBinding(keyCode: 8, carbonModifiers: HotKeyModifiers.option))
    }
}
