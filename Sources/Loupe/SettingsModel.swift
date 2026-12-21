import AppKit
import LoupeClipboard
import LoupeCore
import Observation
import ServiceManagement

/// Everything the Settings window does, minus the view layer.
///
/// The SwiftUI tabs in `SettingsView.swift` are thin: they read the observable state declared
/// here and call the mutating methods below. Keeping the logic in one `@MainActor` model means
/// the three tabs (and the `NSViewRepresentable` bridge around `ShortcutRecorderControl`) can
/// never drift apart, and the AppKit-only interactions (sheets, panels, alerts) stay in one
/// place next to the state they mutate.
@MainActor
@Observable
final class SettingsModel {
    private enum ProjectLinks {
        static let authorProfile = URL(string: "https://github.com/YPJCoding")!
        static let repository = URL(string: "https://github.com/YPJCoding/Loupe")!
    }

    /// Which of the two global shortcuts a recorder instance edits.
    enum ShortcutKind {
        case launcher
        case clipboard
    }

    // MARK: - Dependencies

    private let preferences: AppPreferences
    private let hotKeys: HotKeyManager
    private let scanner: AppScanner
    private let clipboard: ClipboardCoordinator?

    /// Sheet host, injected by `SettingsWindowController` once the window exists.
    @ObservationIgnored weak var window: NSWindow?

    // MARK: - Callbacks towards `AppDelegate`

    @ObservationIgnored var onHotKeyChanged: (() -> Void)?
    @ObservationIgnored var onStatusBarIconChanged: (() -> Void)?
    @ObservationIgnored var onClipboardSettingsChanged: (() -> Void)?

    // MARK: - General tab state

    private(set) var loginItemStatus: SMAppService.Status = .notRegistered
    private(set) var isUpdatingLoginItem = false
    private(set) var showMenuBarIcon = true
    private(set) var switchToEnglishInput = true
    private(set) var launcherHotKey: HotKeyBinding?
    private(set) var launcherShortcutMessage: String?
    private(set) var isRecordingLauncherShortcut = false

    // MARK: - Search folders state

    private(set) var scanDirectories: [String] = []
    private(set) var missingDirectories: Set<String> = []
    private(set) var selectedDirectory: String?
    private(set) var indexedAppCount = 0

    // MARK: - Clipboard tab state

    private(set) var clipboardEnabled = false
    private(set) var clipboardHotKey: HotKeyBinding?
    private(set) var clipboardShortcutMessage: String?
    private(set) var isAccessibilityTrusted = false
    private(set) var isRecordingShortcut = false

    // MARK: - Bookkeeping

    @ObservationIgnored private var directoryCheck: Task<Void, Never>?
    @ObservationIgnored private var loginTask: Task<Void, Never>?

    init(
        preferences: AppPreferences,
        hotKeys: HotKeyManager,
        scanner: AppScanner,
        clipboard: ClipboardCoordinator?
    ) {
        self.preferences = preferences
        self.hotKeys = hotKeys
        self.scanner = scanner
        self.clipboard = clipboard
        // Read the login-item status synchronously (<1ms) so the switch shows its real state
        // on the first frame instead of animating OFF → ON once the async refresh lands.
        // `handleWindowDidBecomeKey()` still refreshes asynchronously for later changes.
        loginItemStatus = SMAppService.mainApp.status
        showMenuBarIcon = preferences.showStatusBarIcon
        switchToEnglishInput = preferences.switchToEnglishOnOpen
        launcherHotKey = preferences.launcherHotKey
        scanDirectories = preferences.scanDirectories
        indexedAppCount = scanner.indexedAppCount
        clipboardEnabled = preferences.clipboardEnabled
        clipboardHotKey = preferences.clipboardHotKey
        isAccessibilityTrusted = ClipboardAccessibility.isTrusted
    }

    // MARK: - Lifecycle

    /// Called every time the window is presented (also the first time, before the SwiftUI
    /// views have appeared — `@Observable` replays the state into them).
    func refreshAll() {
        refreshLoginItem()
        showMenuBarIcon = preferences.showStatusBarIcon
        switchToEnglishInput = preferences.switchToEnglishOnOpen
        refreshLauncher()
        reloadDirectories(selecting: selectedDirectory, forceCheck: true)
        refreshClipboard()
    }

    func handleWindowDidBecomeKey() {
        refreshLoginItem()
        checkDirectories()
        // Accessibility trust (and hot key registration state) can change while the window is
        // open — the user toggles it in System Settings and comes back.
        refreshLauncher()
        refreshClipboard()
    }

    func cancelTasks() {
        directoryCheck?.cancel()
        directoryCheck = nil
        loginTask?.cancel()
        loginTask = nil
    }

    func refreshIndexedAppCount() {
        indexedAppCount = scanner.indexedAppCount
    }

    // MARK: - General: launch at login

    /// Derived from the system status so the switch always mirrors `SMAppService`.
    var isLaunchAtLoginOn: Bool {
        loginItemStatus == .enabled || loginItemStatus == .requiresApproval
    }

    /// `true` while macOS is waiting for the user to allow the login item.
    var needsLoginApproval: Bool {
        loginItemStatus == .requiresApproval
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard !isUpdatingLoginItem else { return }
        isUpdatingLoginItem = true
        loginTask?.cancel()
        loginTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.isUpdatingLoginItem = false
                self.loginTask = nil
            }
            do {
                let status = try await LoginItemManager.setEnabled(enabled)
                guard !Task.isCancelled else { return }
                self.loginItemStatus = status
            } catch {
                let latestStatus = await LoginItemManager.fetchStatus()
                guard !Task.isCancelled else { return }
                if latestStatus != .requiresApproval || !enabled {
                    self.presentLoginItemError(error)
                }
                self.loginItemStatus = latestStatus
            }
        }
    }

    func refreshLoginItem() {
        guard !isUpdatingLoginItem else { return }
        loginTask?.cancel()
        loginTask = Task { [weak self] in
            let status = await LoginItemManager.fetchStatus()
            guard let self, !Task.isCancelled, !self.isUpdatingLoginItem else { return }
            guard status != self.loginItemStatus else { return }
            self.loginItemStatus = status
        }
    }

    func openLoginItemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private func presentLoginItemError(_ error: Error) {
        guard let window else { return }
        let alert = NSAlert(error: error)
        alert.messageText = L10n.Settings.loginErrorTitle()
        alert.beginSheetModal(for: window, completionHandler: nil)
    }

    // MARK: - General: switches

    func setShowMenuBarIcon(_ enabled: Bool) {
        guard showMenuBarIcon != enabled else { return }
        showMenuBarIcon = enabled
        preferences.showStatusBarIcon = enabled
        onStatusBarIconChanged?()
    }

    func setSwitchToEnglishInput(_ enabled: Bool) {
        guard switchToEnglishInput != enabled else { return }
        switchToEnglishInput = enabled
        preferences.switchToEnglishOnOpen = enabled
    }

    // MARK: - General: launcher shortcut recorder

    func refreshLauncher() {
        launcherHotKey = preferences.launcherHotKey
        refreshLauncherShortcutState()
    }

    /// Surfaces a configured shortcut that could not be registered (owned by another app or a
    /// system shortcut) instead of pretending it is active.
    func refreshLauncherShortcutState() {
        guard !isRecordingLauncherShortcut else { return }
        if preferences.launcherHotKey != nil, hotKeys.activeBinding(for: .launcher) == nil {
            launcherShortcutMessage = hotKeys.error(for: .launcher)?.localizedDescription
        } else {
            launcherShortcutMessage = nil
        }
    }

    /// The recorder asked for a candidate. Returning `nil` accepts it; a message rejects it
    /// and makes the control shake. Transactional registration keeps the old binding on failure.
    func commitLauncherShortcut(_ binding: HotKeyBinding) -> String? {
        // Internal conflict: never shadow the clipboard combination (only registered while enabled).
        if preferences.clipboardEnabled, let clipboard = preferences.clipboardHotKey,
           binding.conflicts(with: clipboard) {
            return L10n.Settings.shortcutConflictClipboard()
        }
        if let activeClipboard = hotKeys.activeBinding(for: .clipboard), binding.conflicts(with: activeClipboard) {
            return L10n.Settings.shortcutConflictClipboard()
        }
        // System conflict: Spotlight / input source / other enabled symbolic shortcuts.
        if hotKeys.systemConflict(for: binding) {
            return L10n.Settings.shortcutConflictSystem()
        }
        do {
            try hotKeys.applyLauncher(binding)
        } catch {
            onHotKeyChanged?()
            return error.localizedDescription
        }
        preferences.launcherHotKey = binding
        launcherHotKey = binding
        launcherShortcutMessage = nil
        onHotKeyChanged?()
        // The launcher shortcut shares the conflict space with the clipboard shortcut.
        refreshClipboardShortcutState()
        return nil
    }

    func clearLauncherShortcut() {
        try? hotKeys.applyLauncher(nil)
        preferences.launcherHotKey = nil
        launcherHotKey = nil
        launcherShortcutMessage = nil
        onHotKeyChanged?()
        refreshClipboardShortcutState()
    }

    func cancelLauncherShortcutRecording() {
        refreshLauncher()
    }

    func showLauncherShortcutMessage(_ message: String?) {
        let trimmed = message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        launcherShortcutMessage = trimmed.isEmpty ? nil : trimmed
    }

    // MARK: - General: search folders

    func selectDirectory(_ path: String?) {
        guard selectedDirectory != path else { return }
        selectedDirectory = path
    }

    func openDirectoryInFinder(_ path: String) {
        guard let normalized = ScanDirectory.normalizeValidated(path),
              NSWorkspace.shared.open(URL(filePath: normalized, directoryHint: .isDirectory)) else {
            NSSound.beep()
            checkDirectories()
            return
        }
    }

    func addDirectory() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = L10n.Settings.addButtonPrompt()
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self, let path = panel.url?.path else { return }
            let updated = ScanDirectory.adding(path, to: self.scanDirectories)
            if updated == self.scanDirectories {
                self.reloadDirectories(selecting: path, forceCheck: true)
            } else {
                self.saveDirectories(updated, selecting: path)
            }
        }
    }

    func removeSelectedDirectory() {
        guard let path = selectedDirectory else { return }
        let row = scanDirectories.firstIndex(of: path) ?? 0
        let remaining = ScanDirectory.removing(path, from: scanDirectories)
        let adjacent = remaining.isEmpty ? nil : remaining[min(row, remaining.count - 1)]
        saveDirectories(remaining, selecting: adjacent)
    }

    func restoreDefaultDirectories() {
        saveDirectories(ScanDirectory.restoringDefaults())
    }

    func rescan() {
        scanner.refresh(force: true)
        checkDirectories()
    }

    private func saveDirectories(_ paths: [String], selecting path: String? = nil) {
        preferences.scanDirectories = paths
        reloadDirectories(selecting: path, forceCheck: true)
        scanner.refresh(force: true)
    }

    private func reloadDirectories(selecting path: String?, forceCheck: Bool = true) {
        scanDirectories = preferences.scanDirectories
        missingDirectories = missingDirectories.intersection(scanDirectories)
        if let path, let normalized = ScanDirectory.normalizeValidated(path),
           let match = scanDirectories.first(where: { ScanDirectory.normalizeValidated($0) == normalized }) {
            selectedDirectory = match
        } else {
            selectedDirectory = nil
        }
        if forceCheck { checkDirectories() }
    }

    private func checkDirectories() {
        directoryCheck?.cancel()
        let paths = scanDirectories
        directoryCheck = Task.detached(priority: .utility) { [weak self] in
            var result: [String: Bool] = [:]
            for path in paths {
                guard !Task.isCancelled else { return }
                guard let normalized = ScanDirectory.normalizeValidated(path) else {
                    result[path] = false
                    continue
                }
                var isDirectory: ObjCBool = false
                let exists = FileManager.default.fileExists(atPath: normalized, isDirectory: &isDirectory)
                result[path] = exists && isDirectory.boolValue
            }
            guard !Task.isCancelled else { return }
            let finalResult = result
            await MainActor.run { [weak self] in
                guard let self, self.scanDirectories == paths else { return }
                self.directoryCheck = nil
                let missing = Set(finalResult.filter { !$0.value }.map(\.key))
                guard missing != self.missingDirectories else { return }
                self.missingDirectories = missing
            }
        }
    }

    // MARK: - Clipboard: master switch

    func setClipboardEnabled(_ enabled: Bool) {
        guard clipboardEnabled != enabled else { return }
        guard enabled else {
            // Turning the feature off wipes history: always ask first, and never treat the
            // destructive choice as the default one.
            requestDisableClipboard()
            return
        }
        clipboard?.setEnabled(true)
        onClipboardSettingsChanged?()
        refreshClipboard()
    }

    private func requestDisableClipboard() {
        presentDestructiveConfirmation(
            title: L10n.Settings.disableConfirmTitle(),
            message: L10n.Settings.disableConfirmMessage(),
            confirmTitle: L10n.Settings.disableConfirmAction()
        ) { [weak self] in
            guard let self else { return }
            self.clipboard?.disableAndWipe()
            self.refreshClipboard()
            self.onClipboardSettingsChanged?()
        } onCancel: { [weak self] in
            // Snap the switch back explicitly instead of waiting for `windowDidBecomeKey`.
            self?.refreshClipboard()
        }
    }

    func refreshClipboard() {
        clipboardEnabled = preferences.clipboardEnabled
        clipboardHotKey = preferences.clipboardHotKey
        refreshClipboardShortcutState()
        refreshAccessibilityStatus()
    }

    // MARK: - Clipboard: shortcut recorder

    /// Surfaces a configured shortcut that could not be registered (owned by another app or a
    /// system shortcut) instead of pretending it is active.
    func refreshClipboardShortcutState() {
        guard !isRecordingShortcut else { return }
        if preferences.clipboardHotKey != nil, hotKeys.activeBinding(for: .clipboard) == nil {
            clipboardShortcutMessage = hotKeys.error(for: .clipboard)?.localizedDescription
        } else {
            clipboardShortcutMessage = nil
        }
    }

    /// The recorder asked for a candidate. Returning `nil` accepts it (and pushes the new
    /// binding back into the views); a message rejects it and makes the control shake.
    func commitClipboardShortcut(_ binding: HotKeyBinding) -> String? {
        // Internal conflict: never shadow the launcher (app search) combination.
        if let launcher = preferences.launcherHotKey, binding.conflicts(with: launcher) {
            return L10n.Settings.shortcutConflictLauncher()
        }
        if let activeLauncher = hotKeys.activeBinding(for: .launcher), binding.conflicts(with: activeLauncher) {
            return L10n.Settings.shortcutConflictLauncher()
        }
        // System conflict: Spotlight / input source / other enabled symbolic shortcuts.
        if hotKeys.systemConflict(for: binding) {
            return L10n.Settings.shortcutConflictSystem()
        }
        do {
            try hotKeys.applyClipboard(binding)
        } catch {
            // Transactional re-registration kept the previous binding alive.
            onClipboardSettingsChanged?()
            return error.localizedDescription
        }
        preferences.clipboardHotKey = binding
        clipboardHotKey = binding
        clipboardShortcutMessage = nil
        onClipboardSettingsChanged?()
        return nil
    }

    func clearClipboardShortcut() {
        try? hotKeys.applyClipboard(nil)
        preferences.clipboardHotKey = nil
        clipboardHotKey = nil
        clipboardShortcutMessage = nil
        onClipboardSettingsChanged?()
    }

    func cancelClipboardShortcutRecording() {
        refreshClipboard()
    }

    func showClipboardShortcutMessage(_ message: String?) {
        let trimmed = message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        clipboardShortcutMessage = trimmed.isEmpty ? nil : trimmed
    }

    func setShortcutRecording(_ recording: Bool, for kind: ShortcutKind) {
        switch kind {
        case .launcher: isRecordingLauncherShortcut = recording
        case .clipboard: isRecordingShortcut = recording
        }
    }

    // MARK: - Clipboard: accessibility & history

    func refreshAccessibilityStatus() {
        isAccessibilityTrusted = ClipboardAccessibility.isTrusted
    }

    func openAccessibilitySettings() {
        ClipboardAccessibility.openSystemSettings()
    }

    func requestClearHistory() {
        presentDestructiveConfirmation(
            title: L10n.Settings.clearHistoryConfirmTitle(),
            message: L10n.Settings.clearHistoryConfirmMessage(),
            confirmTitle: L10n.Settings.clearHistoryConfirmAction()
        ) { [weak self] in
            guard let self else { return }
            self.clipboard?.clearHistory()
            self.refreshClipboard()
            self.onClipboardSettingsChanged?()
        } onCancel: {}
    }

    // MARK: - Destructive confirmation

    /// Presents a sheet whose **default button is Cancel** and whose Escape key also cancels;
    /// the destructive action only runs on an explicit confirmation.
    private func presentDestructiveConfirmation(
        title: String,
        message: String,
        confirmTitle: String,
        onConfirm: @escaping @MainActor () -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        guard let window else {
            onCancel()
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        let cancelButton = alert.addButton(withTitle: L10n.Common.cancel())
        cancelButton.keyEquivalent = "\u{1b}"
        let confirmButton = alert.addButton(withTitle: confirmTitle)
        confirmButton.hasDestructiveAction = true
        if let cell = cancelButton.cell as? NSButtonCell {
            alert.window.defaultButtonCell = cell
        }
        alert.beginSheetModal(for: window) { response in
            if response == .alertSecondButtonReturn {
                onConfirm()
            } else {
                onCancel()
            }
        }
    }

    // MARK: - Project links

    static var authorProfileURL: URL { ProjectLinks.authorProfile }

    static var repositoryURL: URL { ProjectLinks.repository }
}
