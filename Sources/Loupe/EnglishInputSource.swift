import Carbon
import Foundation

@MainActor
final class EnglishInputSource {
    private static let preferredIDs = ["com.apple.keylayout.ABC", "com.apple.keylayout.US"]

    private var cachedSource: TISInputSource?
    private var previousSource: TISInputSource?
    private var previousSourceID: String?
    private var switchedSourceID: String?
    private var observer: NSObjectProtocol?

    init() {
        let name = Notification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String)
        observer = DistributedNotificationCenter.default().addObserver(
            forName: name,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.cachedSource = nil
            }
        }
    }

    isolated deinit {
        if let observer {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
    }

    func select() {
        guard previousSource == nil,
              !IsSecureEventInputEnabled(),
              let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return }
        if isEnglishKeyboardLayout(current) { return }

        if let source = cachedSource, select(source, replacing: current) { return }
        cachedSource = nil

        if let preferred = findPreferredEnglishSource(), select(preferred, replacing: current) {
            return
        }
        if let asciiFallback = TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue() {
            _ = select(asciiFallback, replacing: current)
        }
    }

    /// Restores the prior input source only if the user hasn't manually switched sources while the launcher was open.
    func restore() {
        guard let previousSource else { return }
        let expectedID = switchedSourceID
        let priorID = previousSourceID
        self.previousSource = nil
        self.previousSourceID = nil
        self.switchedSourceID = nil

        if let expectedID,
           let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
           let currentID = stringProperty(kTISPropertyInputSourceID, of: current),
           currentID != expectedID,
           currentID != priorID {
            // User manually switched to a third input source; respect their choice.
            return
        }
        // Re-select even when currentID == priorID because TISSelectInputSource is asynchronous and
        // the earlier switch to English may still be in flight when the user presses Esc rapidly.
        TISSelectInputSource(previousSource)
    }

    /// Drops the saved prior input source without restoring it (used when launching another app).
    func discardPendingRestore() {
        previousSource = nil
        previousSourceID = nil
        switchedSourceID = nil
    }

    private func findPreferredEnglishSource() -> TISInputSource? {
        let filters: [String: Any] = [
            kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
            kTISPropertyInputSourceType as String: kTISTypeKeyboardLayout as String,
            kTISPropertyInputSourceIsASCIICapable as String: true,
            kTISPropertyInputSourceIsSelectCapable as String: true
        ]
        guard let result = TISCreateInputSourceList(filters as CFDictionary, false),
              let sources = result.takeRetainedValue() as? [TISInputSource] else { return nil }

        for id in Self.preferredIDs {
            if let match = sources.first(where: { stringProperty(kTISPropertyInputSourceID, of: $0) == id }) {
                return match
            }
        }
        return sources.first(where: { hasEnglishPrimaryLanguage($0) })
    }

    private func select(_ source: TISInputSource, replacing current: TISInputSource) -> Bool {
        if CFEqual(source, current) { return true }
        guard TISSelectInputSource(source) == noErr else { return false }
        cachedSource = source
        previousSource = current
        previousSourceID = stringProperty(kTISPropertyInputSourceID, of: current)
        switchedSourceID = stringProperty(kTISPropertyInputSourceID, of: source)
        return true
    }

    private func isEnglishKeyboardLayout(_ source: TISInputSource) -> Bool {
        if let id = stringProperty(kTISPropertyInputSourceID, of: source), Self.preferredIDs.contains(id) {
            return true
        }
        guard stringProperty(kTISPropertyInputSourceType, of: source) == kTISTypeKeyboardLayout as String else {
            return false
        }
        return hasEnglishPrimaryLanguage(source)
    }

    private func hasEnglishPrimaryLanguage(_ source: TISInputSource) -> Bool {
        guard let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages) else { return false }
        let cfRef = Unmanaged<CFTypeRef>.fromOpaque(raw).takeUnretainedValue()
        guard CFGetTypeID(cfRef) == CFArrayGetTypeID(),
              let languages = cfRef as? [String],
              let primary = languages.first else { return false }
        return primary == "en" || primary.hasPrefix("en-")
    }

    private func stringProperty(_ key: CFString, of source: TISInputSource) -> String? {
        guard let raw = TISGetInputSourceProperty(source, key) else { return nil }
        let cfRef = Unmanaged<CFTypeRef>.fromOpaque(raw).takeUnretainedValue()
        guard CFGetTypeID(cfRef) == CFStringGetTypeID() else { return nil }
        return cfRef as? String
    }
}
