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

        public static func cancel(in language: AppLanguage = .current) -> String {
            pick(en: "Cancel", zh: "取消", language: language)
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

        // MARK: - About section

        public static func aboutTab(in language: AppLanguage = .current) -> String {
            pick(en: "About", zh: "关于", language: language)
        }

        public static func authorLabel(in language: AppLanguage = .current) -> String {
            pick(en: "Author", zh: "作者", language: language)
        }

        public static func repositoryLabel(in language: AppLanguage = .current) -> String {
            pick(en: "Repository", zh: "源码仓库", language: language)
        }

        // MARK: - Clipboard section

        public static func clipboardSection(in language: AppLanguage = .current) -> String {
            pick(en: "Clipboard", zh: "剪贴板", language: language)
        }

        public static func enableClipboard(in language: AppLanguage = .current) -> String {
            pick(en: "Enable clipboard history", zh: "启用剪贴板历史", language: language)
        }

        public static func clipboardShortcut(in language: AppLanguage = .current) -> String {
            pick(en: "Clipboard shortcut", zh: "剪贴板快捷键", language: language)
        }

        public static func clipboardShortcutHint(in language: AppLanguage = .current) -> String {
            pick(
                en: "Opens clipboard history from anywhere.",
                zh: "在任意位置唤出剪贴板历史。",
                language: language
            )
        }

        public static func noShortcut(in language: AppLanguage = .current) -> String {
            pick(en: "None", zh: "未设置", language: language)
        }

        public static func accessibilityPermission(in language: AppLanguage = .current) -> String {
            pick(en: "Accessibility permission", zh: "辅助功能权限", language: language)
        }

        public static func accessibilityGranted(in language: AppLanguage = .current) -> String {
            pick(en: "Granted", zh: "已授权", language: language)
        }

        public static func accessibilityDenied(in language: AppLanguage = .current) -> String {
            pick(en: "Not granted", zh: "未授权", language: language)
        }

        public static func accessibilityGrantAction(in language: AppLanguage = .current) -> String {
            pick(en: "Grant Access…", zh: "前往授权", language: language)
        }

        public static func accessibilityHint(in language: AppLanguage = .current) -> String {
            pick(
                en: "Pasting after Return needs Accessibility permission. Without it, Return only copies to the clipboard.",
                zh: "回车自动粘贴需要辅助功能权限；未授权时仅复制到剪贴板。",
                language: language
            )
        }

        public static func clearHistory(in language: AppLanguage = .current) -> String {
            pick(en: "Clear History…", zh: "清空历史记录…", language: language)
        }

        public static func clearHistoryConfirmTitle(in language: AppLanguage = .current) -> String {
            pick(en: "Clear all clipboard history?", zh: "清空全部剪贴板历史？", language: language)
        }

        public static func clearHistoryConfirmMessage(in language: AppLanguage = .current) -> String {
            pick(
                en: "Every record — including pinned items — will be permanently deleted. The current system clipboard is unaffected.",
                zh: "所有记录（包括置顶项）都将被永久删除。系统当前剪贴板内容不受影响。",
                language: language
            )
        }

        public static func clearHistoryConfirmAction(in language: AppLanguage = .current) -> String {
            pick(en: "Clear History", zh: "清空历史记录", language: language)
        }

        /// Row label of the Clipboard tab's destructive "clear history" action.
        public static func historyLabel(in language: AppLanguage = .current) -> String {
            pick(en: "History", zh: "历史记录", language: language)
        }

        /// Group title of the Clipboard tab's second section (Accessibility + history maintenance).
        public static func permissionsAndHistorySection(in language: AppLanguage = .current) -> String {
            pick(en: "Permissions & History", zh: "权限与历史", language: language)
        }

        public static func disableConfirmTitle(in language: AppLanguage = .current) -> String {
            pick(en: "Turn off clipboard history?", zh: "关闭剪贴板历史？", language: language)
        }

        public static func disableConfirmMessage(in language: AppLanguage = .current) -> String {
            pick(
                en: "Loupe will stop recording and permanently delete all clipboard history and pinned items. The current system clipboard is not cleared.",
                zh: "Loupe 将停止记录，并永久删除所有剪贴板历史与置顶项。系统当前剪贴板不会被清空。",
                language: language
            )
        }

        public static func disableConfirmAction(in language: AppLanguage = .current) -> String {
            pick(en: "Turn Off & Delete", zh: "关闭并删除", language: language)
        }

        /// Shown inside the recorder while it is waiting for a key combination.
        public static func recordingShortcut(in language: AppLanguage = .current) -> String {
            pick(en: "Press shortcut…", zh: "请按下快捷键…", language: language)
        }

        /// Tooltip / accessibility label of the recorder's clear button.
        public static func clearShortcut(in language: AppLanguage = .current) -> String {
            pick(en: "Clear Shortcut", zh: "清除快捷键", language: language)
        }

        /// Shown when the recorded combination is a bare key or only uses ⇧.
        public static func shortcutNeedsModifier(in language: AppLanguage = .current) -> String {
            pick(
                en: "Include ⌘, ⌥ or ⌃ together with another key.",
                zh: "请同时按下 ⌘、⌥ 或 ⌃ 与另一个按键。",
                language: language
            )
        }

        /// Inline message when the recorded combination equals the launcher (search) shortcut.
        public static func shortcutConflictLauncher(in language: AppLanguage = .current) -> String {
            pick(
                en: "Already used by the launcher shortcut. Choose another combination.",
                zh: "与启动搜索快捷键冲突，请换一个组合。",
                language: language
            )
        }

        /// Inline message when the recorded combination equals the clipboard shortcut.
        public static func shortcutConflictClipboard(in language: AppLanguage = .current) -> String {
            pick(
                en: "Already used by the clipboard shortcut. Choose another combination.",
                zh: "与剪贴板快捷键冲突，请换一个组合。",
                language: language
            )
        }

        /// Inline message when the recorded combination is taken by an enabled system shortcut.
        public static func shortcutConflictSystem(in language: AppLanguage = .current) -> String {
            pick(
                en: "Already used by a system shortcut. Disable it in System Settings or choose another.",
                zh: "该组合已被系统快捷键占用，请在系统设置中停用或换一个组合。",
                language: language
            )
        }
    }

    public enum Clipboard {
        public static func searchPlaceholder(in language: AppLanguage = .current) -> String {
            pick(en: "Search Clipboard", zh: "搜索剪贴板", language: language)
        }

        public static func searchAccessibilityLabel(in language: AppLanguage = .current) -> String {
            pick(en: "Search clipboard history", zh: "搜索剪贴板历史", language: language)
        }

        public static func resultsAccessibilityLabel(in language: AppLanguage = .current) -> String {
            pick(en: "Clipboard history", zh: "剪贴板历史", language: language)
        }

        public static func pinnedAccessibility(in language: AppLanguage = .current) -> String {
            pick(en: "Pinned", zh: "已置顶", language: language)
        }

        public static func footerHintText(in language: AppLanguage = .current) -> String {
            pick(
                en: "↵ Paste · ⌘⇧P Pin · ⌘⇧⌫ Delete",
                zh: "↵ 粘贴 · ⌘⇧P 置顶 · ⌘⇧⌫ 删除",
                language: language
            )
        }

        public static func footerHintImage(in language: AppLanguage = .current) -> String {
            pick(
                en: "↵ Paste · Space Preview · ⌘⇧P Pin · ⌘⇧⌫ Delete",
                zh: "↵ 粘贴 · Space 预览 · ⌘⇧P 置顶 · ⌘⇧⌫ 删除",
                language: language
            )
        }

        public static func footerCount(_ shown: Int, limit: Int, in language: AppLanguage = .current) -> String {
            "\(shown) / \(limit)"
        }

        public static func emptyTitle(in language: AppLanguage = .current) -> String {
            pick(en: "No clipboard history yet", zh: "暂无剪贴板记录", language: language)
        }

        public static func emptySubtitle(in language: AppLanguage = .current) -> String {
            pick(
                en: "Copy some text or an image and it shows up here.",
                zh: "复制文本或图片后会自动出现在这里。",
                language: language
            )
        }

        public static func noMatchTitle(in language: AppLanguage = .current) -> String {
            pick(en: "No matching records", zh: "没有匹配的记录", language: language)
        }

        public static func noMatchSubtitle(in language: AppLanguage = .current) -> String {
            pick(en: "Try a different keyword.", zh: "试试其他关键词。", language: language)
        }

        public static func disabledTitle(in language: AppLanguage = .current) -> String {
            pick(en: "Clipboard history is off", zh: "剪贴板历史已关闭", language: language)
        }

        public static func disabledSubtitle(in language: AppLanguage = .current) -> String {
            pick(
                en: "Turn it on in Settings → Clipboard.",
                zh: "请在「设置 → 剪贴板」中开启。",
                language: language
            )
        }

        public static func disabledDuringSearch(in language: AppLanguage = .current) -> String {
            pick(en: "Enable clipboard history in Settings", zh: "请在设置中开启剪贴板历史", language: language)
        }

        public static func imageTitle(width: Int, height: Int, in language: AppLanguage = .current) -> String {
            pick(en: "Image · \(width) × \(height)", zh: "图片 · \(width) × \(height)", language: language)
        }

        public static func imageSubtitle(byteCount: Int, source: String?, in language: AppLanguage = .current) -> String {
            var parts = ["PNG", byteCountText(byteCount)]
            if let source, !source.isEmpty { parts.append(source) }
            return parts.joined(separator: " · ")
        }

        public static func colorSubtitle(red: Int, green: Int, blue: Int, alpha: Int, in language: AppLanguage = .current) -> String {
            if alpha >= 255 {
                return "R \(red) · G \(green) · B \(blue)"
            }
            return "R \(red) · G \(green) · B \(blue) · A \(alpha)"
        }

        /// Subtitle for text rows. `truncated` signals that the stats only scanned a bounded
        /// prefix of a very long record (so counts are lower bounds, rendered with `+`).
        public static func textSubtitle(
            lineCount: Int,
            characterCount: Int,
            truncated: Bool = false,
            source: String?,
            in language: AppLanguage = .current
        ) -> String {
            var parts: [String] = []
            if let source, !source.isEmpty { parts.append(source) }
            if truncated {
                parts.append(pick(en: "\(lineCount)+ lines", zh: "\(lineCount)+ 行", language: language))
                parts.append(pick(en: "\(characterCount)+ chars", zh: "\(characterCount)+ 字符", language: language))
            } else {
                if lineCount > 1 {
                    parts.append(pick(en: "\(lineCount) lines", zh: "\(lineCount) 行", language: language))
                }
                parts.append(pick(en: "\(characterCount) chars", zh: "\(characterCount) 字符", language: language))
            }
            return parts.joined(separator: " · ")
        }

        public static func byteCountText(_ byteCount: Int, in language: AppLanguage = .current) -> String {
            let bytes = Double(max(0, byteCount))
            if bytes < 1024 { return "\(Int(bytes)) B" }
            let kilobytes = bytes / 1024
            if kilobytes < 1024 { return String(format: "%.0f KB", kilobytes) }
            let megabytes = kilobytes / 1024
            if megabytes < 1024 { return String(format: "%.1f MB", megabytes) }
            return String(format: "%.2f GB", megabytes / 1024)
        }

        public static func relativeTime(since date: Date, now: Date = Date(), in language: AppLanguage = .current) -> String {
            let seconds = max(0, now.timeIntervalSince(date))
            if seconds < 45 {
                return pick(en: "Just now", zh: "刚刚", language: language)
            }
            let minutes = Int(seconds / 60)
            if minutes < 60 {
                return pick(en: "\(max(1, minutes))m ago", zh: "\(max(1, minutes)) 分钟前", language: language)
            }
            let hours = minutes / 60
            if hours < 24 {
                return pick(en: "\(hours)h ago", zh: "\(hours) 小时前", language: language)
            }
            let days = hours / 24
            if days < 7 {
                return pick(en: "\(days)d ago", zh: "\(days) 天前", language: language)
            }
            let weeks = days / 7
            return pick(en: "\(weeks)w ago", zh: "\(weeks) 周前", language: language)
        }

        public static func pinMenuAction(isPinned: Bool, in language: AppLanguage = .current) -> String {
            isPinned
                ? pick(en: "Unpin", zh: "取消置顶", language: language)
                : pick(en: "Pin", zh: "置顶", language: language)
        }

        public static func pasteMenuAction(in language: AppLanguage = .current) -> String {
            pick(en: "Paste", zh: "粘贴", language: language)
        }

        public static func pasteOriginalFormatMenuAction(in language: AppLanguage = .current) -> String {
            pick(en: "Paste with Original Format", zh: "粘贴原格式", language: language)
        }

        public static func deleteMenuAction(in language: AppLanguage = .current) -> String {
            pick(en: "Delete", zh: "删除", language: language)
        }
    }

    public enum HotKey {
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
