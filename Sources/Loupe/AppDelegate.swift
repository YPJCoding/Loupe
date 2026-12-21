import AppKit
import Darwin
import LoupeClipboard
import LoupeCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static var reopenNotificationName: Notification.Name {
        let bundleID = Bundle.main.bundleIdentifier ?? "io.github.ypjcoding.loupe"
        return Notification.Name("\(bundleID).reopen")
    }

    private let preferences = AppPreferences()
    private lazy var scanner = AppScanner(preferences: preferences)
    private let hotKeys = HotKeyManager()
    private lazy var clipboardPaths = ClipboardPaths.defaultBaseDirectory()
    private lazy var clipboardDatabase = ClipboardDatabase(baseDirectory: clipboardPaths)
    private lazy var clipboardImageStore = ClipboardImageStore(baseDirectory: clipboardPaths)
    private lazy var clipboard = ClipboardCoordinator(
        preferences: preferences,
        repository: clipboardDatabase,
        imageStore: clipboardImageStore
    )
    private lazy var launcher = LauncherPanel(
        preferences: preferences,
        clipboardPaths: ClipboardPaths(baseDirectory: clipboardPaths)
    )
    private lazy var pasteService = ClipboardPasteService(coordinator: clipboard)
    private var settings: SettingsWindowController?
    private var englishInputSource: EnglishInputSource?
    private var statusItem: NSStatusItem?
    private var hotKeyWarningItem: NSMenuItem?
    private lazy var statusBarIcon: NSImage = Self.makeStatusBarIcon()
    private var isDuplicateInstance = false
    private var instanceLockFD: Int32 = -1
    private var reopenObserver: NSObjectProtocol?
    private var clipboardRefreshToken: UInt64 = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !terminateIfAnotherInstanceIsRunning() else { return }
        observeRemoteReopen()
        configureMainMenu()
        configureClipboard()
        configureLauncher()
        scanner.onUpdate = { [weak self] entries in
            self?.launcher.setEntries(entries)
            self?.settings?.updateIndexedAppCount()
        }
        hotKeys.onPress = { [weak self] action in self?.handleHotKey(action) }
        configureStatusMenu()
        scanner.refresh()
        applyHotKeys()
        updateStatusItemUI()
    }

    /// Registers the launcher shortcut (unless explicitly cleared) plus — only while the
    /// clipboard master switch is on — the user-recordable clipboard shortcut. With the feature
    /// off the combination is never registered, staying free for the system and other apps.
    /// A failure keeps the previous binding and is surfaced in Settings. With no launcher
    /// shortcut and no menu-bar icon the user can still reopen Loupe.app to show the panel.
    private func applyHotKeys() {
        _ = try? hotKeys.applyLauncher(preferences.launcherHotKey)
        applyClipboardHotKey()
    }

    /// Keeps the clipboard global hot key in lockstep with the master switch: registered the
    /// instant the feature is turned on, released (`nil`) the instant it is turned off.
    private func applyClipboardHotKey() {
        guard preferences.clipboardEnabled else {
            try? hotKeys.applyClipboard(nil)
            return
        }
        do {
            try hotKeys.applyClipboard(preferences.clipboardHotKey)
        } catch {
            // Transactional registration kept the previous binding; the Settings tab explains why.
        }
    }

    private func configureClipboard() {
        clipboard.onHistoryChanged = { [weak self] in
            self?.scheduleClipboardRefresh()
        }
        // A wipe reports an empty history directly: reloading from disk would re-create the
        // empty `clipboard.sqlite` + image folders the wipe has just deleted.
        clipboard.onHistoryCleared = { [weak self] in
            self?.publishEmptyClipboardHistory()
        }
        clipboard.onError = { [weak self] _ in
            self?.updateStatusItemUI()
        }
        clipboard.applyPreferences()
    }

    private func configureLauncher() {
        launcher.onLaunch = { [weak self] entry in self?.open(entry) }
        launcher.onOpenSettings = { [weak self] in self?.openSettings() }
        launcher.onDidBecomeKey = { [weak self] mode in
            self?.applyInputSource(for: mode)
        }
        launcher.onModeChanged = { [weak self] mode in
            self?.applyInputSource(for: mode)
        }
        launcher.onHide = { [weak self] reason in
            guard let self else { return }
            switch reason {
            case .dismissed:
                self.englishInputSource?.restore()
            case .launchedApplication:
                self.englishInputSource?.discardPendingRestore()
            }
        }
        launcher.canRestoreFocusAfterQuickLook = { [weak self] in
            guard let self else { return true }
            let ownPID = ProcessInfo.processInfo.processIdentifier
            guard let front = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return true }
            guard let target = self.pasteService.target else {
                return front == ownPID
            }
            return front == target.pid || front == ownPID
        }
        // Every paste / copy activation goes through the paste service: write back + record the
        // ignored change count first, then (when enabled & trusted) deliver ⌘V to the target app.
        launcher.onClipboardCopy = { [weak self] item, plainTextOnly in
            self?.pasteService.handlePaste(item: item, plainTextOnly: plainTextOnly)
        }
        launcher.onClipboardTogglePin = { [weak self] item in
            guard let self else { return }
            let coordinator = self.clipboard
            Task { await coordinator.setPinned(id: item.id, isPinned: !item.isPinned) }
        }
        launcher.onClipboardDelete = { [weak self] item in
            guard let self else { return }
            let coordinator = self.clipboard
            Task { await coordinator.delete(id: item.id) }
        }
        launcher.setClipboardAvailability(clipboardAvailability)
    }

    /// Applies the "switch to English input" preference — but **never** in clipboard mode:
    /// forcing an ASCII layout would make searching Chinese clipboard records painful.
    private func applyInputSource(for mode: LauncherPanel.PanelMode) {
        switch mode {
        case .clipboard:
            englishInputSource?.restore()
        case .applications:
            guard preferences.switchToEnglishOnOpen else { return }
            let inputSource = englishInputSource ?? {
                let instance = EnglishInputSource()
                englishInputSource = instance
                return instance
            }()
            inputSource.select()
        }
    }

    private var clipboardAvailability: LauncherPanel.ClipboardAvailability {
        switch clipboard.state {
        case .disabled: .disabled
        case .recording: .recording
        }
    }

    /// Reloads clipboard history off the main thread and pushes it (plus the current
    /// recording state) into the launcher. Stale loads are dropped by monotonic token.
    private func scheduleClipboardRefresh() {
        clipboardRefreshToken &+= 1
        let token = clipboardRefreshToken
        let coordinator = clipboard
        Task { [weak self] in
            let items = await coordinator.loadHistory()
            guard let self, token == self.clipboardRefreshToken else { return }
            self.launcher.setClipboardAvailability(self.clipboardAvailability)
            self.launcher.setClipboardItems(items)
            if items.isEmpty {
                self.launcher.clearThumbnailCache()
            }
            self.updateStatusItemUI()
        }
    }

    /// Publishes an empty history straight to the launcher after a wipe.
    ///
    /// Deliberately does **not** reload from disk: `loadHistory()` would call
    /// `openIfNeeded()` and re-create an empty `clipboard.sqlite`, `Images/` and
    /// `Thumbnails/` immediately after the wipe removed them. Bumping the refresh token also
    /// invalidates any load that was already in flight.
    private func publishEmptyClipboardHistory() {
        clipboardRefreshToken &+= 1
        launcher.setClipboardAvailability(clipboardAvailability)
        launcher.setClipboardItems([])
        launcher.clearThumbnailCache()
        updateStatusItemUI()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openLauncher()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        if instanceLockFD >= 0 {
            Darwin.close(instanceLockFD)
            instanceLockFD = -1
        }
        guard !isDuplicateInstance else { return }
        if let reopenObserver {
            DistributedNotificationCenter.default().removeObserver(reopenObserver)
            self.reopenObserver = nil
        }
        englishInputSource?.restore()
        hotKeys.stop()
        clipboard.shutdown()
    }

    private func terminateIfAnotherInstanceIsRunning() -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else { return false }

        if let lockAcquired = acquireInstanceLock(bundleID: bundleID) {
            if lockAcquired { return false }
            notifyExistingInstanceAndTerminate(bundleID: bundleID)
            return true
        }

        // Fallback if the Application Support directory is unavailable.
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let hasExisting = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleID)
            .contains { $0.processIdentifier != currentPID && !$0.isTerminated }
        guard hasExisting else { return false }

        notifyExistingInstanceAndTerminate(bundleID: bundleID)
        return true
    }

    private func acquireInstanceLock(bundleID: String) -> Bool? {
        guard let supportDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let appDir = supportDir.appending(path: bundleID, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)
        let lockPath = appDir.appending(path: "instance.lock").path
        let fd = Darwin.open(lockPath, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return nil }
        if flock(fd, LOCK_EX | LOCK_NB) == 0 {
            instanceLockFD = fd
            return true
        }
        let err = errno
        Darwin.close(fd)
        return err == EWOULDBLOCK ? false : nil
    }

    private func notifyExistingInstanceAndTerminate(bundleID: String) {
        isDuplicateInstance = true
        DistributedNotificationCenter.default().postNotificationName(
            Self.reopenNotificationName,
            object: bundleID,
            userInfo: nil,
            deliverImmediately: true
        )
        NSApp.terminate(nil)
    }

    private func observeRemoteReopen() {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        reopenObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.reopenNotificationName,
            object: bundleID,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.openLauncher()
            }
        }
    }

    private func updateStatusItemUI() {
        let hasFailure = preferences.launcherHotKey != nil && hotKeys.activeBinding(for: .launcher) == nil
        statusItem?.isVisible = preferences.showStatusBarIcon || hasFailure
        if hasFailure {
            let warningImage = NSImage(systemSymbolName: "exclamationmark.magnifyingglass", accessibilityDescription: "Loupe")
                ?? statusBarIcon
            warningImage.isTemplate = true
            statusItem?.button?.image = warningImage
        } else {
            statusItem?.button?.image = statusBarIcon
        }
        statusItem?.button?.toolTip = hasFailure
            ? L10n.StatusBar.shortcutUnavailableTooltip()
            : "Loupe"

        hotKeyWarningItem?.isHidden = !hasFailure
        if hasFailure {
            let reason = hotKeys.lastError?.localizedDescription ?? L10n.StatusBar.shortcutInUseFallback()
            hotKeyWarningItem?.title = L10n.StatusBar.shortcutUnavailableItem(reason: reason)
        }

    }

    private func configureMainMenu() {
        let mainMenu = NSMenu()

        // Application menu
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        addItem(L10n.Menu.settings(), action: #selector(openSettings), keyEquivalent: ",", to: appMenu)
        appMenu.addItem(.separator())
        addItem(L10n.Menu.quit(), action: #selector(quit), keyEquivalent: "q", to: appMenu)
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // Standard Edit menu so text fields and NSOpenPanel support ⌘A/C/V/X/Z across all keyboard layouts.
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: L10n.Menu.edit())
        editMenu.addItem(withTitle: L10n.Menu.undo(), action: Selector(("undo:")), keyEquivalent: "z")
        let redo = NSMenuItem(title: L10n.Menu.redo(), action: Selector(("redo:")), keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L10n.Menu.cut(), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L10n.Menu.copy(), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L10n.Menu.paste(), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L10n.Menu.selectAll(), action: #selector(NSResponder.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)
        launcher.editMenu = editMenu

        // Standard Window menu for ⌘W / ⌘M.
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: L10n.Menu.window())
        windowMenu.addItem(withTitle: L10n.Menu.closeWindow(), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: L10n.Menu.minimize(), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        NSApp.mainMenu = mainMenu
    }

    private func configureStatusMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = statusBarIcon
        let menu = NSMenu()

        let warning = NSMenuItem(title: "", action: #selector(openSettings), keyEquivalent: "")
        warning.target = self
        warning.isHidden = true
        menu.addItem(warning)
        hotKeyWarningItem = warning

        addItem(L10n.Menu.open(), action: #selector(openLauncher), to: menu)
        menu.addItem(.separator())
        addItem(L10n.Menu.settings(), action: #selector(openSettings), keyEquivalent: ",", to: menu)
        menu.addItem(.separator())
        addItem(L10n.Menu.quit(), action: #selector(quit), keyEquivalent: "q", to: menu)
        item.menu = menu
        item.isVisible = preferences.showStatusBarIcon
        statusItem = item
    }

    private static func makeStatusBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }

            let box = CGRect(x: 1.0, y: 1.0, width: 16.0, height: 16.0)
            let squircle = NSBezierPath(roundedRect: box, xRadius: 3.8, yRadius: 3.8)
            let scale = box.width / 1024.0
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: box.minX + x * scale, y: box.minY + y * scale)
            }

            let mCenter = pt(514, 504)
            let ringR = 268.0 * scale
            let handleStart = pt(514 + 268 * 0.7071, 504 + 268 * 0.7071)
            let handleEnd = pt(514 + 720 * 0.7071, 504 + 720 * 0.7071)

            func strokeMagnifier(ringWidth: CGFloat, handleWidth: CGFloat) {
                ctx.setLineWidth(ringWidth)
                ctx.strokeEllipse(in: CGRect(x: mCenter.x - ringR, y: mCenter.y - ringR, width: ringR * 2, height: ringR * 2))
                ctx.setLineCap(.butt)
                ctx.setLineWidth(handleWidth)
                ctx.move(to: handleStart)
                ctx.addLine(to: handleEnd)
                ctx.strokePath()
            }

            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            ctx.saveGState()
            squircle.addClip()

            // Solid squircle badge
            NSColor.black.setFill()
            squircle.fill()

            // Subtle translucent-cutout 3x3 app grid echoing the Liquid Glass app icon
            ctx.saveGState()
            ctx.setBlendMode(.destinationOut)
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.36).cgColor)
            let tileSize: CGFloat = 184.0
            let tileGap: CGFloat = 62.0
            let tileRadius: CGFloat = 44.0
            let gridSpan = 3.0 * tileSize + 2.0 * tileGap
            let gridStart = (1024.0 - gridSpan) / 2.0
            for row in 0..<3 {
                for col in 0..<3 {
                    let origin = pt(
                        gridStart + CGFloat(col) * (tileSize + tileGap),
                        gridStart + CGFloat(row) * (tileSize + tileGap)
                    )
                    let rect = CGRect(x: origin.x, y: origin.y, width: tileSize * scale, height: tileSize * scale)
                    let tilePath = CGPath(
                        roundedRect: rect,
                        cornerWidth: tileRadius * scale,
                        cornerHeight: tileRadius * scale,
                        transform: nil
                    )
                    ctx.addPath(tilePath)
                    ctx.fillPath()
                }
            }
            ctx.restoreGState()

            // Solid guard rim around the magnifier to cleanly separate it from the background "A"
            NSColor.black.setStroke()
            strokeMagnifier(ringWidth: 3.1, handleWidth: 3.9)

            // Full-contrast clear cutout magnifier ring + bottom-right handle as the primary focal shape
            ctx.saveGState()
            ctx.setBlendMode(.clear)
            strokeMagnifier(ringWidth: 1.75, handleWidth: 2.55)
            ctx.restoreGState()

            ctx.restoreGState()
            ctx.endTransparencyLayer()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Loupe"
        return image
    }

    private func addItem(_ title: String, action: Selector, keyEquivalent: String = "", to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        menu.addItem(item)
    }

    @objc private func openLauncher() {
        guard !launcher.isLauncherVisible else { return }
        launcher.show(mode: .applications)
        scanner.refresh()
    }

    /// Global hot key router (design §1.1 state table).
    ///
    /// | panel state            | launcher hot key            | clipboard hot key                  |
    /// |------------------------|-----------------------------|------------------------------------|
    /// | hidden                 | open app search             | open clipboard history             |
    /// | app search visible     | hide                        | switch to clipboard in place       |
    /// | clipboard visible      | switch to app search in place | hide                             |
    private func handleHotKey(_ action: HotKeyActionID) {
        switch action {
        case .launcher:
            guard launcher.isLauncherVisible else {
                openLauncher()
                return
            }
            if launcher.mode == .applications {
                launcher.hide(reason: .dismissed)
            } else {
                launcher.setMode(.applications)
            }
        case .clipboard:
            guard clipboard.state != .disabled else {
                if launcher.isLauncherVisible { launcher.hide(reason: .dismissed) }
                openSettings()
                return
            }
            guard launcher.isLauncherVisible else {
                pasteService.captureTarget()
                scheduleClipboardRefresh()
                launcher.show(mode: .clipboard)
                return
            }
            if launcher.mode == .clipboard {
                launcher.hide(reason: .dismissed)
            } else {
                // In-place switch: keep the panel where it is, clear the query, refresh history.
                pasteService.captureTarget()
                scheduleClipboardRefresh()
                launcher.setMode(.clipboard)
            }
        }
    }

    @objc private func openSettings() {
        if settings == nil {
            let controller = SettingsWindowController(
                preferences: preferences,
                hotKeys: hotKeys,
                scanner: scanner,
                clipboard: clipboard
            )
            controller.onClose = { [weak self] in self?.settings = nil }
            controller.onHotKeyChanged = { [weak self] in self?.updateStatusItemUI() }
            controller.onStatusBarIconChanged = { [weak self] in self?.updateStatusItemUI() }
            controller.onClipboardSettingsChanged = { [weak self] in
                // Master switch or shortcut changed: register / release the clipboard hot key.
                self?.applyClipboardHotKey()
                self?.updateStatusItemUI()
            }
            settings = controller
        }
        // Mark hide reason before presenting Settings because `makeKeyAndOrderFront` synchronously
        // triggers `launcher.windowDidResignKey`; presenting first keeps WindowServer activation reliable.
        launcher.prepareHide(reason: .launchedApplication)
        settings?.present()
        launcher.hide(reason: .launchedApplication)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func open(_ entry: AppEntry) {
        Task {
            do {
                _ = try await NSWorkspace.shared.openApplication(at: entry.url, configuration: .init())
                preferences.recordLaunch(at: entry.path)
                launcher.launchCountsDidChange()
            } catch {
                showLaunchError(L10n.Launcher.cannotOpenApp(name: entry.displayName), message: error.localizedDescription)
            }
        }
    }

    private func showLaunchError(_ title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: L10n.Common.ok())
        NSApp.activate(ignoringOtherApps: true)
        if let settingsWindow = settings?.window, settingsWindow.isVisible {
            alert.beginSheetModal(for: settingsWindow)
        } else {
            alert.runModal()
        }
    }
}
