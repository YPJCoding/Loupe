import AppKit
import ApplicationServices

/// Tiny wrapper around the Accessibility (AX) trust check used by auto-paste.
///
/// Auto-paste (milestone 3) is the only feature that needs this permission; clipboard
/// history itself works without it. Kept in the clipboard module so both the Settings
/// status row and the future `ClipboardPasteService` share one source of truth.
public enum ClipboardAccessibility {
    /// `true` when Loupe is trusted for Accessibility (i.e. allowed to post `⌘V` events).
    public static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Opens System Settings → Privacy & Security → Accessibility.
    @MainActor
    public static func openSystemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}
