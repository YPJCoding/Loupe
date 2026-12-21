import Foundation
import LoupeCore
import Testing

@MainActor
struct AppPreferencesTests {
    @Test func defaultsAreRegisteredCleanly() {
        let suiteName = "loupe.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = AppPreferences(defaults: defaults)
        #expect(prefs.launcherHotKey == .defaultLauncher)
        #expect(prefs.switchToEnglishOnOpen == true)
        #expect(prefs.showStatusBarIcon == true)
        #expect(prefs.scanDirectories == ScanDirectory.defaults)
        #expect(prefs.launcherPosition == .defaultPosition)
        #expect(prefs.launchCounts.isEmpty)

        prefs.showStatusBarIcon = false
        #expect(prefs.showStatusBarIcon == false)
    }

    @Test func corruptedLaunchCountsOnlyDropInvalidEntries() {
        let suiteName = "loupe.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(
            [
                "/Applications/Good.app": 5,
                "/Applications/Negative.app": -3,
                "/Applications/Zero.app": 0,
                "/Applications/BadString.app": "oops",
                "/Applications/BoolValue.app": true,
                "/Applications/Overflow.app": Double.greatestFiniteMagnitude,
                "/Applications/Inf.app": Double.infinity,
                "": 99
            ] as [String: Any],
            forKey: "launchCounts"
        )

        let prefs = AppPreferences(defaults: defaults)
        #expect(prefs.launchCounts == ["/Applications/Good.app": 5])

        prefs.recordLaunch(at: "/Applications/Good.app")
        #expect(prefs.launchCounts["/Applications/Good.app"] == 6)

        prefs.pruneLaunchCounts(keeping: Set(["/Applications/Other.app"]))
        #expect(prefs.launchCounts.isEmpty)
    }

    @Test func corruptedCoordinatesFallBackToDefaultInsteadOfTopLeftZero() {
        let suiteName = "loupe.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set("corrupted", forKey: "centerXRatio")
        defaults.set(true, forKey: "topYRatio")

        let prefs = AppPreferences(defaults: defaults)
        #expect(prefs.launcherPosition == .defaultPosition)
    }

    @Test func scanDirectoriesSanitizeInvalidStoredPaths() {
        let suiteName = "loupe.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(["", "   ", "relative/dir", "/Applications"], forKey: "scanDirectories")
        let prefs = AppPreferences(defaults: defaults)
        #expect(prefs.scanDirectories == ["/Applications"])
    }

    @Test func launcherHotKeyDefaultsRoundTripsAndClears() {
        let suiteName = "loupe.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let prefs = AppPreferences(defaults: defaults)
        #expect(prefs.launcherHotKey == .defaultLauncher)
        let custom = HotKeyBinding(keyCode: 8, carbonModifiers: HotKeyModifiers.option)
        prefs.launcherHotKey = custom
        #expect(prefs.launcherHotKey == custom)
        #expect(AppPreferences(defaults: defaults).launcherHotKey == custom)
        prefs.launcherHotKey = nil
        #expect(prefs.launcherHotKey == nil)
        #expect(AppPreferences(defaults: defaults).launcherHotKey == nil)
        prefs.launcherHotKey = .defaultLauncher
        #expect(prefs.launcherHotKey == .defaultLauncher)
    }

    @Test func launcherHotKeyMigratesLegacyPreset() {
        let cases: [(String, HotKeyBinding)] = [
            ("commandSpace", HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.command)),
            ("cmdSpace", HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.command)),
            ("optionSpace", .defaultLauncher),
            ("optSpace", .defaultLauncher),
            ("controlSpace", HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.control)),
            ("ctrlSpace", HotKeyBinding(keyCode: 49, carbonModifiers: HotKeyModifiers.control)),
            ("optReturn", HotKeyBinding(keyCode: 36, carbonModifiers: HotKeyModifiers.option))
        ]
        for (legacy, expected) in cases {
            let suiteName = "loupe.tests.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suiteName)!
            defer { defaults.removePersistentDomain(forName: suiteName) }
            defaults.set(legacy, forKey: "hotKeyPreset")
            #expect(AppPreferences(defaults: defaults).launcherHotKey == expected)
        }
    }

    @Test func launcherHotKeyMigrationFallsBackAndRespectsClearedAndStored() {
        do {
            let suiteName = "loupe.tests.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suiteName)!
            defer { defaults.removePersistentDomain(forName: suiteName) }
            defaults.set("nonsense", forKey: "hotKeyPreset")
            #expect(AppPreferences(defaults: defaults).launcherHotKey == .defaultLauncher)
        }
        do {
            let suiteName = "loupe.tests.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suiteName)!
            defer { defaults.removePersistentDomain(forName: suiteName) }
            defaults.set("cmdSpace", forKey: "hotKeyPreset")
            let prefs = AppPreferences(defaults: defaults)
            prefs.launcherHotKey = nil
            #expect(prefs.launcherHotKey == nil)
            #expect(AppPreferences(defaults: defaults).launcherHotKey == nil)
        }
        do {
            let suiteName = "loupe.tests.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suiteName)!
            defer { defaults.removePersistentDomain(forName: suiteName) }
            defaults.set("cmdSpace", forKey: "hotKeyPreset")
            let prefs = AppPreferences(defaults: defaults)
            let custom = HotKeyBinding(keyCode: 9, carbonModifiers: HotKeyModifiers.command | HotKeyModifiers.shift)
            prefs.launcherHotKey = custom
            #expect(AppPreferences(defaults: defaults).launcherHotKey == custom)
        }
    }
}
