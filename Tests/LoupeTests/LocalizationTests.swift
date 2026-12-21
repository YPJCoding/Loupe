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
                L10n.Settings.aboutTab(in: language),
                L10n.Settings.authorLabel(in: language),
                L10n.Settings.repositoryLabel(in: language),
                L10n.Settings.versionTooltip(version: "1.0.0", build: "1", in: language),
                L10n.Settings.authorProfileTooltip(in: language),
                L10n.Settings.projectRepositoryTooltip(in: language),
                L10n.Settings.clipboardSection(in: language),
                L10n.Settings.enableClipboard(in: language),
                L10n.Settings.clipboardShortcut(in: language),
                L10n.Settings.accessibilityPermission(in: language),
                L10n.Settings.accessibilityGranted(in: language),
                L10n.Settings.accessibilityDenied(in: language),
                L10n.Settings.accessibilityGrantAction(in: language),
                L10n.Settings.accessibilityHint(in: language),
                L10n.Settings.clearHistory(in: language),
                L10n.Settings.historyLabel(in: language),
                L10n.Settings.permissionsAndHistorySection(in: language),
                L10n.Settings.recordingShortcut(in: language),
                L10n.Settings.clearShortcut(in: language),
                L10n.Settings.shortcutNeedsModifier(in: language),
                L10n.Settings.shortcutConflictLauncher(in: language),
                L10n.Settings.shortcutConflictClipboard(in: language),
                L10n.Settings.shortcutConflictSystem(in: language),
                L10n.Clipboard.textSubtitle(lineCount: 3, characterCount: 2048, truncated: true, source: nil, in: language),
                L10n.HotKey.alreadyInUse(in: language),
                L10n.LoginItem.permissionDenied(in: language)
            ]

            for text in samples {
                #expect(!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    /// Footer hints and menu wording follow the simplified behaviour: Return always pastes,
    /// keeping the original format is an explicit per-record action.
    @Test func clipboardChromeWordingReflectsSimplifiedBehaviour() {
        #expect(L10n.Clipboard.footerHintText(in: .simplifiedChinese) == "↵ 粘贴 · ⌘⇧P 置顶 · ⌘⇧⌫ 删除")
        #expect(L10n.Clipboard.footerHintText(in: .english) == "↵ Paste · ⌘⇧P Pin · ⌘⇧⌫ Delete")
        #expect(L10n.Clipboard.footerHintImage(in: .simplifiedChinese) == "↵ 粘贴 · Space 预览 · ⌘⇧P 置顶 · ⌘⇧⌫ 删除")
        #expect(L10n.Clipboard.footerHintImage(in: .english) == "↵ Paste · Space Preview · ⌘⇧P Pin · ⌘⇧⌫ Delete")
        #expect(L10n.Clipboard.pasteOriginalFormatMenuAction(in: .simplifiedChinese) == "粘贴原格式")
        #expect(L10n.Settings.accessibilityHint(in: .simplifiedChinese)
            == "回车自动粘贴需要辅助功能权限；未授权时仅复制到剪贴板。")
        #expect(L10n.Clipboard.footerCount(3, limit: 200, in: .english) == "3 / 200")
        #expect(L10n.Settings.historyLabel(in: .simplifiedChinese) == "历史记录")
        #expect(L10n.Settings.historyLabel(in: .english) == "History")
        #expect(L10n.Settings.permissionsAndHistorySection(in: .simplifiedChinese) == "权限与历史")
        #expect(L10n.Settings.permissionsAndHistorySection(in: .english) == "Permissions & History")
    }
}
