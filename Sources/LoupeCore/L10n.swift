import Foundation

public enum AppLanguage: Equatable, Sendable {
    case english
    case simplifiedChinese

    public static var current: Self {
        resolve(preferredLanguages: Locale.preferredLanguages)
    }

    public static func resolve(preferredLanguages: [String]) -> Self {
        for identifier in preferredLanguages {
            let lower = identifier.lowercased()
            if lower.hasPrefix("zh") {
                return .simplifiedChinese
            }
            if lower.hasPrefix("en") {
                return .english
            }
        }
        return .english
    }
}

public enum L10n {
    @inline(__always)
    private static func pick(en: String, zh: String, language: AppLanguage = .current) -> String {
        switch language {
        case .english: en
        case .simplifiedChinese: zh
        }
    }

    public enum Common {
        public static func ok(in language: AppLanguage = .current) -> String {
            pick(en: "OK", zh: "好", language: language)
        }

        public static func warning(in language: AppLanguage = .current) -> String {
            pick(en: "Warning", zh: "警告", language: language)
        }

        public static func openSystemSettings(in language: AppLanguage = .current) -> String {
            pick(en: "Open System Settings", zh: "打开系统设置", language: language)
        }
    }

    public enum Menu {
        public static func open(in language: AppLanguage = .current) -> String {
            pick(en: "Open", zh: "打开", language: language)
        }

        public static func settings(in language: AppLanguage = .current) -> String {
            pick(en: "Settings", zh: "设置", language: language)
        }

        public static func quit(in language: AppLanguage = .current) -> String {
            pick(en: "Quit", zh: "退出", language: language)
        }

        public static func edit(in language: AppLanguage = .current) -> String {
            pick(en: "Edit", zh: "编辑", language: language)
        }

        public static func undo(in language: AppLanguage = .current) -> String {
            pick(en: "Undo", zh: "撤销", language: language)
        }

        public static func redo(in language: AppLanguage = .current) -> String {
            pick(en: "Redo", zh: "重做", language: language)
        }

        public static func cut(in language: AppLanguage = .current) -> String {
            pick(en: "Cut", zh: "剪切", language: language)
        }

        public static func copy(in language: AppLanguage = .current) -> String {
            pick(en: "Copy", zh: "拷贝", language: language)
        }

        public static func paste(in language: AppLanguage = .current) -> String {
            pick(en: "Paste", zh: "粘贴", language: language)
        }

        public static func selectAll(in language: AppLanguage = .current) -> String {
            pick(en: "Select All", zh: "全选", language: language)
        }

        public static func window(in language: AppLanguage = .current) -> String {
            pick(en: "Window", zh: "窗口", language: language)
        }

        public static func closeWindow(in language: AppLanguage = .current) -> String {
            pick(en: "Close Window", zh: "关闭窗口", language: language)
        }

        public static func minimize(in language: AppLanguage = .current) -> String {
            pick(en: "Minimize", zh: "最小化", language: language)
        }
    }

    public enum StatusBar {
        public static func shortcutUnavailableTooltip(in language: AppLanguage = .current) -> String {
            pick(
                en: "Loupe (Shortcut unavailable — update in Settings)",
                zh: "Loupe（快捷键未生效，请在设置中调整）",
                language: language
            )
        }

        public static func shortcutUnavailableItem(reason: String, in language: AppLanguage = .current) -> String {
            pick(
                en: "Shortcut unavailable (\(reason)) — Open Settings",
                zh: "快捷键未生效（\(reason)）— 前往设置",
                language: language
            )
        }

        public static func shortcutInUseFallback(in language: AppLanguage = .current) -> String {
            pick(en: "Shortcut already in use", zh: "快捷键已被占用", language: language)
        }
    }

    public enum Launcher {
        public static func searchPlaceholder(in language: AppLanguage = .current) -> String {
            pick(en: "Search Apps", zh: "搜索应用", language: language)
        }

        public static func searchAccessibilityLabel(in language: AppLanguage = .current) -> String {
            pick(en: "Search apps or calculate", zh: "搜索应用或输入算式", language: language)
        }

        public static func resultsAccessibilityLabel(in language: AppLanguage = .current) -> String {
            pick(en: "Search results", zh: "应用搜索结果", language: language)
        }

        public static func returnKeyAccessibility(in language: AppLanguage = .current) -> String {
            pick(en: "Return", zh: "回车", language: language)
        }

        public static func calculationCopySuffix(in language: AppLanguage = .current) -> String {
            pick(
                en: "· Return to copy",
                zh: "· 回车复制",
                language: language
            )
        }

        public static func cannotOpenApp(name: String, in language: AppLanguage = .current) -> String {
            pick(en: "Unable to open \(name)", zh: "无法打开 \(name)", language: language)
        }
    }

    public enum Settings {
        public static func title(in language: AppLanguage = .current) -> String {
            pick(en: "Settings", zh: "设置", language: language)
        }

        public static func generalSection(in language: AppLanguage = .current) -> String {
            pick(en: "General", zh: "通用", language: language)
        }

        public static func launchAtLogin(in language: AppLanguage = .current) -> String {
            pick(en: "Launch at login", zh: "登录时打开", language: language)
        }

        public static func showMenuBarIcon(in language: AppLanguage = .current) -> String {
            pick(en: "Show menu bar icon", zh: "显示菜单栏图标", language: language)
        }

        public static func hiddenMenuBarIconHint(in language: AppLanguage = .current) -> String {
            pick(
                en: "When hidden, open Loupe with your shortcut and press ⌘, for Settings.",
                zh: "隐藏后可按快捷键呼出搜索框，再按 ⌘, 打开设置。",
                language: language
            )
        }

        public static func switchToEnglishInput(in language: AppLanguage = .current) -> String {
            pick(en: "Switch to English input", zh: "自动切换英文输入", language: language)
        }

        public static func shortcut(in language: AppLanguage = .current) -> String {
            pick(en: "Shortcut", zh: "快捷键", language: language)
        }

        public static func loginApprovalHint(in language: AppLanguage = .current) -> String {
            pick(
                en: "Allow in System Settings → General → Login Items & Extensions.",
                zh: "请在「系统设置 → 通用 → 登录项与扩展」中允许。",
                language: language
            )
        }

        public static func loginErrorTitle(in language: AppLanguage = .current) -> String {
            pick(en: "Unable to update Launch at login", zh: "无法设置登录时打开", language: language)
        }

        public static func searchFoldersSection(in language: AppLanguage = .current) -> String {
            pick(en: "Search Folders", zh: "扫描目录", language: language)
        }

        public static func indexedAppsCount(_ count: Int, in language: AppLanguage = .current) -> String {
            switch language {
            case .english:
                count == 1 ? "1 app indexed" : "\(count) apps indexed"
            case .simplifiedChinese:
                "已索引 \(count) 个应用"
            }
        }

        public static func emptyFoldersHint(in language: AppLanguage = .current) -> String {
            pick(en: "Click + to add a folder", zh: "点击 + 添加扫描目录", language: language)
        }

        public static func missingFolderBadge(in language: AppLanguage = .current) -> String {
            pick(en: "Missing", zh: "不存在", language: language)
        }

        public static func addFolder(in language: AppLanguage = .current) -> String {
            pick(en: "Add Folder", zh: "添加目录", language: language)
        }

        public static func removeFolder(in language: AppLanguage = .current) -> String {
            pick(en: "Remove Folder", zh: "移除目录", language: language)
        }

        public static func resetDefaults(in language: AppLanguage = .current) -> String {
            pick(en: "Reset", zh: "恢复默认", language: language)
        }

        public static func rescan(in language: AppLanguage = .current) -> String {
            pick(en: "Rescan", zh: "重新扫描", language: language)
        }

        public static func addButtonPrompt(in language: AppLanguage = .current) -> String {
            pick(en: "Add", zh: "添加", language: language)
        }

        public static func versionTooltip(version: String, build: String?, in language: AppLanguage = .current) -> String {
            let detail = if let build, !build.isEmpty { "\(version) (\(build))" } else { version }
            return pick(en: "Version \(detail)", zh: "版本 \(detail)", language: language)
        }

        public static func authorProfileTooltip(in language: AppLanguage = .current) -> String {
            pick(en: "Open YPJCoding's GitHub profile", zh: "打开作者主页 (YPJCoding)", language: language)
        }

        public static func projectRepositoryTooltip(in language: AppLanguage = .current) -> String {
            pick(en: "Open Loupe on GitHub", zh: "打开项目主页 (GitHub)", language: language)
        }
    }

    public enum HotKey {
        public static func conflictSpotlight(in language: AppLanguage = .current) -> String {
            pick(
                en: "Disable the conflicting shortcut in System Settings → Keyboard → Keyboard Shortcuts → Spotlight.",
                zh: "请在「系统设置 → 键盘 → 键盘快捷键 → 聚焦」中关闭对应快捷键。",
                language: language
            )
        }

        public static func conflictOptionSpace(in language: AppLanguage = .current) -> String {
            pick(
                en: "Disable the conflicting ⌥ Space shortcut in System Settings or another app.",
                zh: "请在系统设置或其他应用中停用占用 ⌥ Space 的快捷键。",
                language: language
            )
        }

        public static func conflictInputSource(in language: AppLanguage = .current) -> String {
            pick(
                en: "Disable the conflicting shortcut in System Settings → Keyboard → Keyboard Shortcuts → Input Sources.",
                zh: "请在「系统设置 → 键盘 → 键盘快捷键 → 输入法」中关闭对应快捷键。",
                language: language
            )
        }

        public static func alreadyInUse(in language: AppLanguage = .current) -> String {
            pick(
                en: "This shortcut is already in use by the system or another app.",
                zh: "此快捷键已被系统或其他应用占用。",
                language: language
            )
        }

        public static func registrationFailed(status: Int32, in language: AppLanguage = .current) -> String {
            pick(
                en: "Unable to register this shortcut (error \(status)).",
                zh: "无法设置此快捷键（错误 \(status)）。",
                language: language
            )
        }

        public static func cannotSetTitle(preset: String, in language: AppLanguage = .current) -> String {
            pick(en: "Unable to set \(preset)", zh: "无法设置 \(preset)", language: language)
        }

        public static func stillUsing(preset: String, in language: AppLanguage = .current) -> String {
            pick(en: "Still using \(preset).", zh: "当前仍使用 \(preset)。", language: language)
        }

        public static func noActiveShortcut(in language: AppLanguage = .current) -> String {
            pick(en: "No global shortcut is currently active.", zh: "当前没有生效的快捷键。", language: language)
        }
    }

    public enum LoginItem {
        public static func permissionDenied(in language: AppLanguage = .current) -> String {
            pick(
                en: "macOS declined login item registration. Make sure Loupe is in Applications with a valid signature, or allow it in System Settings.",
                zh: "系统拒绝注册登录项。请确认应用位于「应用程序」目录并具完整签名，或在系统设置中手动允许。",
                language: language
            )
        }
    }
}
