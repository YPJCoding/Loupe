import LoupeCore
import Testing

struct LocalizationTests {
    @Test func resolvesPreferredLanguages() {
        #expect(AppLanguage.resolve(preferredLanguages: ["zh-Hans-CN", "en-US"]) == .simplifiedChinese)
        #expect(AppLanguage.resolve(preferredLanguages: ["zh-Hant-TW", "en"]) == .simplifiedChinese)
        #expect(AppLanguage.resolve(preferredLanguages: ["en-US", "zh-Hans-CN"]) == .english)
        #expect(AppLanguage.resolve(preferredLanguages: ["ja-JP", "fr-FR"]) == .english)
        #expect(AppLanguage.resolve(preferredLanguages: []) == .english)
    }

    @Test func formatsIndexedCountsAndPlurals() {
        #expect(L10n.Settings.indexedAppsCount(0, in: .english) == "0 apps indexed")
        #expect(L10n.Settings.indexedAppsCount(1, in: .english) == "1 app indexed")
        #expect(L10n.Settings.indexedAppsCount(42, in: .english) == "42 apps indexed")
        #expect(L10n.Settings.indexedAppsCount(42, in: .simplifiedChinese) == "已索引 42 个应用")
    }

    @Test func allCoreStringsAreNonEmptyInBothLanguages() {
        for language in [AppLanguage.english, .simplifiedChinese] {
            let samples = [
                L10n.Common.ok(in: language),
                L10n.Common.warning(in: language),
                L10n.Common.openSystemSettings(in: language),
                L10n.Menu.open(in: language),
                L10n.Menu.settings(in: language),
                L10n.Menu.quit(in: language),
                L10n.Launcher.searchPlaceholder(in: language),
                L10n.Launcher.calculationCopySuffix(in: language),
                L10n.Settings.title(in: language),
                L10n.Settings.launchAtLogin(in: language),
                L10n.Settings.showMenuBarIcon(in: language),
                L10n.Settings.hiddenMenuBarIconHint(in: language),
                L10n.Settings.switchToEnglishInput(in: language),
                L10n.Settings.shortcut(in: language),
                L10n.Settings.searchFoldersSection(in: language),
                L10n.Settings.versionTooltip(version: "1.0.0", build: "1", in: language),
                L10n.Settings.authorProfileTooltip(in: language),
                L10n.Settings.projectRepositoryTooltip(in: language),
                L10n.HotKey.alreadyInUse(in: language),
                L10n.LoginItem.permissionDenied(in: language)
            ] + HotKeyPreset.allCases.map { $0.conflictHint(in: language) }

            for text in samples {
                #expect(!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
