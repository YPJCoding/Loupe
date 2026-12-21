import AppKit
import LoupeCore

/// Return-to-paste pipeline for clipboard history.
///
/// Every "paste / copy" activation of a record follows the same order:
/// 1. write the record back to `NSPasteboard.general` and immediately record the resulting
///    `changeCount` in the coordinator's ignore list (exact self-write loop guard),
/// 2. the launcher hides itself (done synchronously by `LauncherPanel` right after this call),
/// 3. **always** try to paste: when Loupe is trusted for Accessibility and the captured target
///    application is still alive, activate the target, wait briefly (~45 ms) for the activation
///    to settle, confirm it is frontmost and post `⌘V` through `CGEvent` (`.cghidEventTap`),
/// 4. otherwise the record simply stays on the system clipboard (silent, never a modal alert).
///
/// Return always writes plain text (images stay images); keeping the original rich format is an
/// explicit per-record choice (`⇧↵` / the context menu), never a global preference.
///
/// The system clipboard is never rolled back: restoring the previous clipboard would race with
/// the target app reading it asynchronously and is not what the user asked for.
@MainActor
public final class ClipboardPasteService {
    /// The application that was frontmost when the clipboard panel was summoned.
    /// Only the PID crosses the boundary (`NSRunningApplication` is not `Sendable`).
    public struct PasteTarget: Equatable, Sendable {
        public let pid: pid_t

        public init(pid: pid_t) {
            self.pid = pid
        }
    }

    /// Delay between activating the target app and posting `⌘V`.
    public static let activationSettleDelay: Duration = .milliseconds(45)
    /// `kVK_ANSI_V`.
    private static let ansiVKeyCode: CGKeyCode = 9

    private let coordinator: ClipboardCoordinator

    /// Most recently captured paste target.
    public private(set) var target: PasteTarget?

    /// Last non-Loupe application that became active (fallback when Loupe itself is frontmost
    /// at capture time, e.g. opened from the status bar menu).
    private var lastExternalPID: pid_t?
    private var activationObserver: NSObjectProtocol?

    public init(coordinator: ClipboardCoordinator) {
        self.coordinator = coordinator
        let ownBundleID = Bundle.main.bundleIdentifier
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            // Extract Sendable values before hopping onto the main actor.
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let pid = app?.processIdentifier
            let bundleID = app?.bundleIdentifier
            MainActor.assumeIsolated {
                self?.recordActivation(pid: pid, bundleID: bundleID, ownBundleID: ownBundleID)
            }
        }
    }

    isolated deinit {
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
    }

    // MARK: - Target capture

    /// Captures the application the user was in *before* the clipboard panel is shown.
    /// Loupe itself is never accepted as a paste target.
    public func captureTarget() {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownBundleID = Bundle.main.bundleIdentifier
        if let front = NSWorkspace.shared.frontmostApplication {
            let pid = front.processIdentifier
            let isSelf = pid == ownPID || (ownBundleID != nil && front.bundleIdentifier == ownBundleID)
            if !isSelf {
                target = PasteTarget(pid: pid)
                lastExternalPID = pid
                return
            }
        }
        if let lastExternalPID, let app = NSRunningApplication(processIdentifier: lastExternalPID), !app.isTerminated {
            target = PasteTarget(pid: lastExternalPID)
        } else {
            target = nil
        }
    }

    private func recordActivation(pid: pid_t?, bundleID: String?, ownBundleID: String?) {
        guard let pid else { return }
        if pid == ProcessInfo.processInfo.processIdentifier { return }
        if let ownBundleID, bundleID == ownBundleID { return }
        lastExternalPID = pid
    }

    // MARK: - Paste

    /// Writes the record back to the pasteboard and always tries to deliver `⌘V` to the captured
    /// target application. `LauncherPanel` hides the panel synchronously right after this returns.
    ///
    /// - Parameters:
    ///   - item: the selected record.
    ///   - plainTextOnly: `true` (the Return default) drops the rich representation; `false` keeps
    ///     the original format for records that actually carry one (`⇧↵` / context menu).
    public func handlePaste(item: ClipboardItem, plainTextOnly: Bool) {
        // 1. Write back + exact self-write loop guard (`ignoredChangeCount`).
        guard coordinator.copyToPasteboard(item: item, plainTextOnly: plainTextOnly) else { return }

        // 2. Permission / target checks — the record simply stays on the system clipboard when
        //    Accessibility trust or a live target app is missing (never a modal alert).
        guard ClipboardAccessibility.isTrusted else { return }
        guard let target else { return }
        guard let application = NSRunningApplication(processIdentifier: target.pid), !application.isTerminated else {
            return
        }

        let settleDelay = Self.activationSettleDelay
        Task { @MainActor [weak self] in
            // Let the current event turn finish so `LauncherPanel` has already ordered out.
            await Task.yield()
            guard let self, self.target == target, !application.isTerminated else { return }
            // Cooperative activation: hand activation over to the app the user came from.
            NSApp.yieldActivation(to: application)
            application.activate(options: [])
            try? await Task.sleep(for: settleDelay)
            guard !Task.isCancelled else { return }
            guard self.target == target, ClipboardAccessibility.isTrusted, !application.isTerminated else {
                return
            }
            // Never type `⌘V` into the wrong app: confirm the target is really frontmost,
            // polling up to 3 times (40 ms each). Otherwise leave the record on the clipboard.
            var isFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier == target.pid
            if !isFrontmost {
                for _ in 0..<3 {
                    try? await Task.sleep(for: .milliseconds(40))
                    if NSWorkspace.shared.frontmostApplication?.processIdentifier == target.pid {
                        isFrontmost = true
                        break
                    }
                }
            }
            guard isFrontmost else { return }
            self.postCommandV()
        }
    }

    /// Posts `⌘V` through a HID-level `CGEvent` pair. Returns `false` when the events could not
    /// be created.
    @discardableResult
    public func postCommandV() -> Bool {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: Self.ansiVKeyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: Self.ansiVKeyCode, keyDown: false) else {
            return false
        }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(12))
            up.post(tap: .cghidEventTap)
        }
        return true
    }
}
