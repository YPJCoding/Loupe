import AppKit
import LoupeClipboard
import LoupeCore
import SwiftUI

/// Hosts the SwiftUI Settings tabs inside an AppKit `NSTabViewController` so the window gets the
/// native macOS settings toolbar (three tabs) and a fixed content size — switching tabs never
/// resizes or re-centres the window.
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    /// Fixed host content size. All three tabs share it, so the window never jumps when the user
    /// switches tabs (each tab scrolls inside the `Form` instead).
    static let contentSize = NSSize(width: 480, height: 440)

    private let preferences: AppPreferences
    private let hotKeys: HotKeyManager
    private let scanner: AppScanner
    private let clipboard: ClipboardCoordinator?

    private var model: SettingsModel?
    private var tabViewController: NSTabViewController?

    var onClose: (() -> Void)?
    var onHotKeyChanged: (() -> Void)?
    var onStatusBarIconChanged: (() -> Void)?
    var onClipboardSettingsChanged: (() -> Void)?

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
        super.init(window: nil)
    }

    required init?(coder: NSCoder) { nil }

    func present() {
        let isFirstPresentation = window == nil
        if isFirstPresentation {
            window = makeWindow()
        }
        guard let window else { return }
        model?.refreshAll()
        if isFirstPresentation {
            window.setContentSize(Self.contentSize)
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
        model?.refreshIndexedAppCount()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        model?.handleWindowDidBecomeKey()
    }

    func windowWillClose(_ notification: Notification) {
        model?.cancelTasks()
        model = nil
        tabViewController = nil
        window?.delegate = nil
        window = nil
        onClose?()
    }

    // MARK: - Window

    private func makeWindow() -> NSWindow {
        let model = SettingsModel(
            preferences: preferences,
            hotKeys: hotKeys,
            scanner: scanner,
            clipboard: clipboard
        )
        model.onHotKeyChanged = { [weak self] in self?.onHotKeyChanged?() }
        model.onStatusBarIconChanged = { [weak self] in self?.onStatusBarIconChanged?() }
        model.onClipboardSettingsChanged = { [weak self] in self?.onClipboardSettingsChanged?() }
        self.model = model

        let tabs = makeTabViewController(model: model)
        tabViewController = tabs

        let window = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.contentSize),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.isFloatingPanel = false
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = false
        window.title = L10n.Settings.title()
        window.titlebarAppearsTransparent = false
        // `.preference` + a hairline separator is what makes the tabs read as the native
        // macOS settings toolbar instead of a generic toolbar.
        window.toolbarStyle = .preference
        window.titlebarSeparatorStyle = .line
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentViewController = tabs
        window.setContentSize(Self.contentSize)
        model.window = window
        return window
    }

    /// Three SwiftUI tabs hosted by `NSTabViewController`, whose `.toolbar` tab style provides the
    /// native settings toolbar (SF Symbol + title per tab).
    private func makeTabViewController(model: SettingsModel) -> NSTabViewController {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        // The window title follows the selected tab, and the toolbar shows the panes —
        // never both the tab label and a duplicated in-content heading.
        tabs.canPropagateSelectedChildViewControllerTitle = true
        // No cross-fade/slide: the content size is fixed, so an animated transition only adds
        // the impression that the window is moving.
        tabs.transitionOptions = []

        let general = NSHostingController(rootView: GeneralSettingsView(model: model))
        general.title = L10n.Settings.generalSection()
        // The Form is laid out by the tab view controller inside the fixed-size window; without
        // this the hosting controller would publish a preferred content size of its own.
        general.sizingOptions = []
        tabs.addTabViewItem(
            makeTabItem(
                viewController: general,
                label: L10n.Settings.generalSection(),
                symbol: "gearshape"
            )
        )

        let clipboard = NSHostingController(rootView: ClipboardSettingsView(model: model))
        clipboard.title = L10n.Settings.clipboardSection()
        clipboard.sizingOptions = []
        tabs.addTabViewItem(
            makeTabItem(
                viewController: clipboard,
                label: L10n.Settings.clipboardSection(),
                symbol: "list.clipboard"
            )
        )

        let about = NSHostingController(rootView: AboutSettingsView())
        about.title = L10n.Settings.aboutTab()
        about.sizingOptions = []
        tabs.addTabViewItem(
            makeTabItem(
                viewController: about,
                label: L10n.Settings.aboutTab(),
                symbol: "info.circle"
            )
        )

        return tabs
    }

    private func makeTabItem(
        viewController: NSViewController,
        label: String,
        symbol: String
    ) -> NSTabViewItem {
        let item = NSTabViewItem(viewController: viewController)
        item.label = label
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
        return item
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
}
