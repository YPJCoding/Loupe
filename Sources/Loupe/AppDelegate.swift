import AppKit
import Darwin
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
    private lazy var launcher = LauncherPanel(preferences: preferences)
    private var settings: SettingsWindowController?
    private var englishInputSource: EnglishInputSource?
    private var statusItem: NSStatusItem?
    private var hotKeyWarningItem: NSMenuItem?
    private lazy var statusBarIcon: NSImage = Self.makeStatusBarIcon()
    private var isDuplicateInstance = false
    private var instanceLockFD: Int32 = -1
    private var reopenObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !terminateIfAnotherInstanceIsRunning() else { return }
        observeRemoteReopen()
        configureMainMenu()
        launcher.onLaunch = { [weak self] entry in self?.open(entry) }
        launcher.onOpenSettings = { [weak self] in self?.openSettings() }
        launcher.onDidBecomeKey = { [weak self] in
            guard let self, self.preferences.switchToEnglishOnOpen else { return }
            let inputSource = self.englishInputSource ?? {
                let instance = EnglishInputSource()
                self.englishInputSource = instance
                return instance
            }()
            inputSource.select()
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
        scanner.onUpdate = { [weak self] entries in
            self?.launcher.setEntries(entries)
            self?.settings?.updateIndexedAppCount()
        }
        hotKeys.onPress = { [weak self] in self?.toggleLauncher() }
        configureStatusMenu()
        scanner.refresh()
        _ = try? hotKeys.apply(preferences.hotKeyPreset)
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
        let hasFailure = hotKeys.activePreset == nil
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
        launcher.show()
        scanner.refresh()
    }

    private func toggleLauncher() {
        if launcher.isLauncherVisible {
            launcher.hide(reason: .dismissed)
        } else {
            openLauncher()
        }
    }

    @objc private func openSettings() {
        if settings == nil {
            let controller = SettingsWindowController(preferences: preferences, hotKeys: hotKeys, scanner: scanner)
            controller.onClose = { [weak self] in self?.settings = nil }
            controller.onHotKeyChanged = { [weak self] in self?.updateStatusItemUI() }
            controller.onStatusBarIconChanged = { [weak self] in self?.updateStatusItemUI() }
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
