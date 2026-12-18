import AppKit
import LoupeCore

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let preferences: AppPreferences
    private let hotKeys: HotKeyManager
    private let scanner: AppScanner
    private var settingsViewController: SettingsViewController?

    var onClose: (() -> Void)?
    var onHotKeyChanged: (() -> Void)?
    var onStatusBarIconChanged: (() -> Void)?

    init(preferences: AppPreferences, hotKeys: HotKeyManager, scanner: AppScanner) {
        self.preferences = preferences
        self.hotKeys = hotKeys
        self.scanner = scanner
        super.init(window: nil)
    }

    required init?(coder: NSCoder) { nil }

    func present() {
        let isFirstPresentation = window == nil
        if isFirstPresentation {
            window = makeWindow()
        }
        guard let window, let settingsViewController else { return }
        settingsViewController.refreshAll()
        resizeToFit(animate: !isFirstPresentation)
        if isFirstPresentation {
            centerOnPointerScreen(window)
        } else if !window.isOnActiveSpace {
            // Re-order out before re-showing so `.moveToActiveSpace` reliably pulls an existing
            // settings window onto the current Space.
            window.orderOut(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    func updateIndexedAppCount() {
        settingsViewController?.updateIndexedAppCount()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        settingsViewController?.handleWindowDidBecomeKey()
    }

    func windowWillClose(_ notification: Notification) {
        settingsViewController?.cancelTasks()
        settingsViewController = nil
        window?.delegate = nil
        window = nil
        onClose?()
    }

    private func makeWindow() -> NSWindow {
        let controller = SettingsViewController(preferences: preferences, hotKeys: hotKeys, scanner: scanner)
        controller.onPreferredHeightChanged = { [weak self] in
            self?.resizeToFit(animate: true)
        }
        controller.onHotKeyChanged = { [weak self] in
            self?.onHotKeyChanged?()
        }
        controller.onStatusBarIconChanged = { [weak self] in
            self?.onStatusBarIconChanged?()
        }
        settingsViewController = controller

        let window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: SettingsLayout.width, height: 360),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.isFloatingPanel = false
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = false
        window.title = L10n.Settings.title()
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentViewController = controller
        return window
    }

    private func centerOnPointerScreen(_ window: NSWindow) {
        guard let screen = ScreenGeometry.screen(containing: NSEvent.mouseLocation) ?? NSScreen.main else {
            window.center()
            return
        }
        let frame = screen.visibleFrame
        let origin = NSPoint(
            x: max(frame.minX, min(frame.midX - window.frame.width / 2, frame.maxX - window.frame.width)),
            y: max(frame.minY, min(frame.midY - window.frame.height / 2, frame.maxY - window.frame.height))
        )
        window.setFrameOrigin(origin)
    }

    private func resizeToFit(animate: Bool = true) {
        guard let window, let content = window.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let contentHeight = ceil(content.fittingSize.height)
        guard contentHeight > 0 else { return }
        let targetSize = window.frameRect(
            forContentRect: NSRect(x: 0, y: 0, width: SettingsLayout.width, height: contentHeight)
        ).size
        guard targetSize != window.frame.size else { return }

        var origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - targetSize.height)
        if let visibleFrame = (window.screen ?? NSScreen.main)?.visibleFrame {
            origin.y = max(visibleFrame.minY, min(origin.y, visibleFrame.maxY - targetSize.height))
            origin.x = max(visibleFrame.minX, min(origin.x, visibleFrame.maxX - targetSize.width))
        }
        window.setFrame(NSRect(origin: origin, size: targetSize), display: true, animate: animate && window.isVisible)
    }
}
