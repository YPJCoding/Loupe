import AppKit
import Carbon
import LoupeCore
import UniformTypeIdentifiers

/// Polls `NSPasteboard.general.changeCount` every `0.35s` on the main actor.
///
/// Self-write loop prevention uses an **exact** `changeCount` ignore set (not a fragile
/// time window): after Loupe writes to the pasteboard it records the resulting change
/// count, and the next poll silently consumes it without emitting a change.
///
/// Starting / resuming only sets the baseline to the current `changeCount` so content
/// that existed before capture began is never back-filled.
///
/// **Secure event input** (any focused password field) suppresses capture entirely: the
/// change count is still consumed so the sensitive content is never recorded — not even
/// later, once the password field loses focus.
@MainActor
public final class ClipboardMonitor {
    /// Called on the main actor with the new `changeCount` when a genuine external copy occurs.
    public var onChange: (@MainActor (Int) -> Void)?

    private let pasteboard: NSPasteboard
    private let interval: TimeInterval
    private var timer: Timer?
    private var lastChangeCount: Int
    private var ignoredChangeCounts: Set<Int> = []

    public init(pasteboard: NSPasteboard = .general, interval: TimeInterval = 0.35) {
        self.pasteboard = pasteboard
        self.interval = interval
        self.lastChangeCount = pasteboard.changeCount
    }

    public var isRunning: Bool { timer != nil }

    /// Starts polling, using the current change count as the baseline (no back-fill).
    public func start() {
        // If already running, keep the existing baseline untouched.
        guard timer == nil else { return }
        setBaseline()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Stops polling. History and baseline are retained; call ``start()`` to resume.
    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Marks a `changeCount` produced by Loupe's own pasteboard write as ignorable.
    public func ignore(changeCount: Int) {
        ignoredChangeCounts.insert(changeCount)
        // Drop stale entries that are already behind the baseline to avoid unbounded growth.
        ignoredChangeCounts = ignoredChangeCounts.filter { $0 >= lastChangeCount }
    }

    /// Convenience: ignore whatever the pasteboard's current change count is right now.
    public func ignoreCurrentChangeCount() {
        ignore(changeCount: pasteboard.changeCount)
    }

    /// Reads the current pasteboard into a framework-free ``ClipboardSnapshot``.
    ///
    /// Iterates every `NSPasteboardItem` and filters by **type first**:
    /// - File-reference / privacy markers are recorded (with empty data) so the policy
    ///   excludes the copy, without ever copying their payloads.
    /// - Only candidate text / rich-text / image types have their data read; unknown
    ///   large payloads are never pulled into the main thread.
    public func readSnapshot() -> ClipboardSnapshot {
        let pasteboardItems = pasteboard.pasteboardItems ?? []
        var entries: [ClipboardSnapshot.Entry] = []
        for item in pasteboardItems {
            let types = item.types
            if let marker = types.first(where: { Self.isExcludedType($0.rawValue) }) {
                entries.append(ClipboardSnapshot.Entry(type: marker.rawValue, data: Data()))
                continue
            }
            for type in types where Self.isCandidateType(type.rawValue) {
                let data = item.data(forType: type) ?? Data()
                entries.append(ClipboardSnapshot.Entry(type: type.rawValue, data: data))
            }
        }
        let plain = pasteboard.string(forType: .string)
        return ClipboardSnapshot(changeCount: pasteboard.changeCount, entries: entries, plainText: plain)
    }

    /// File-reference or privacy/sensitive marker types — excluded without reading data.
    private static func isExcludedType(_ identifier: String) -> Bool {
        ClipboardSnapshot.isFileReferenceType(identifier) || ClipboardSnapshot.isPrivacyMarkerType(identifier)
    }

    /// Types whose payload we actually consume. Everything else (PDF, unknown binaries, …)
    /// is skipped so large payloads are never copied on the main thread.
    private static func isCandidateType(_ identifier: String) -> Bool {
        if identifier == ClipboardSnapshot.plainTextType
            || identifier == ClipboardSnapshot.rtfType
            || identifier == ClipboardSnapshot.htmlType {
            return true
        }
        return UTType(identifier)?.conforms(to: .image) ?? false
    }

    private func setBaseline() {
        lastChangeCount = pasteboard.changeCount
    }

    private func poll() {
        let current = pasteboard.changeCount
        guard current != lastChangeCount else { return }
        // The change count is always consumed first, so content produced while secure event
        // input was active can never be captured later either.
        lastChangeCount = current
        if ignoredChangeCounts.remove(current) != nil {
            return
        }
        // A focused password field (or any other secure input) means the copy is sensitive:
        // skip this change entirely. Nothing is read from the pasteboard in that case.
        if IsSecureEventInputEnabled() {
            return
        }
        onChange?(current)
    }
}
