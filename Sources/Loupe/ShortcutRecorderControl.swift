import AppKit
import LoupeCore

/// `24pt` high, `6pt` rounded shortcut recorder used by Settings.
///
/// States:
/// - **idle**: shows the binding glyphs (e.g. `⇧⌘V`) or the "None" placeholder plus a clear button;
/// - **recording**: blue focus ring + "Press shortcut…"; a **local** `keyDown` event monitor
///   captures the combination (nothing leaks into other controls or beeps);
/// - **conflict**: a short horizontal shake. Rejections are reported to the host through
///   ``onMessage`` so it can display an inline reason.
///
/// Keys while recording: `Esc` cancels, `⌫` (delete / forward delete) clears the binding, any
/// other key is combined with the held ⌘/⌥/⌃/⇧ modifiers. Bare keys and ⇧-only combinations are
/// rejected — they would swallow ordinary typing. Modifier keys pressed on their own never
/// produce a `keyDown`, so a "single modifier" press can never be recorded.
@MainActor
final class ShortcutRecorderControl: NSControl {
    private enum Metrics {
        static let height: CGFloat = 24
        static let cornerRadius: CGFloat = 6
        /// Fixed width so the recorder keeps one stable size inside every stack view. Narrow
        /// enough that a Form row never leaves a wide empty slot next to the label, and still
        /// wide enough for `⌃⌥⇧⌘V` and both "press shortcut" placeholders.
        static let width: CGFloat = 112
        static let horizontalPadding: CGFloat = 8
        /// Trailing inset of the clear button; the label occupies the rest while it is hidden.
        static let clearButtonTrailing: CGFloat = 6
        static let clearButtonSize: CGFloat = 14
        static let labelSpacing: CGFloat = 3
    }

    /// Hardware key codes that only represent modifier keys (`⌘ ⌥ ⌃ ⇧ CapsLock Fn`).
    private static let modifierKeyCodes: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]

    /// Size the control pins itself to; exposed so a SwiftUI host can reserve exactly that space.
    static let preferredSize = CGSize(width: Metrics.width, height: Metrics.height)

    // MARK: Public interface

    /// The binding currently displayed (owned by the host: the control never mutates it itself).
    var binding: HotKeyBinding? {
        didSet {
            guard binding != oldValue else { return }
            updateDisplay()
        }
    }

    /// Called with a structurally valid candidate. Return `nil` to accept it (the host applies the
    /// binding and updates ``binding``), or a localized message to reject it (the control shakes).
    var onCommit: ((HotKeyBinding) -> String?)?

    /// Called when the user clears the shortcut (`⌫` while recording or the clear button).
    var onClear: (() -> Void)?

    /// Called when recording ends without a new binding (`Esc`, focus loss).
    var onCancel: (() -> Void)?

    /// Reports rejection messages (`nil` clears the previous one).
    var onMessage: ((String?) -> Void)?

    /// Reports recording state changes so a SwiftUI host can keep refreshing its own state
    /// without pushing a binding back into a recorder that is mid-capture.
    var onRecordingChanged: ((Bool) -> Void)?

    private(set) var isRecording = false

    // MARK: Subviews & state

    private let label = NSTextField(labelWithString: "")
    private let clearButton = NSButton()
    private var keyMonitor: Any?
    private var windowObserver: NSObjectProtocol?
    private var hoverTrackingArea: NSTrackingArea?
    private var isHovered = false
    /// The label either stops before the clear button or — while the button is hidden or the
    /// control is recording — uses the full inner width. Exactly one is active at a time.
    private var labelTrailingToButton: NSLayoutConstraint!
    private var labelTrailingToEdge: NSLayoutConstraint!
    private var isClearButtonVisible = false

    // MARK: Init

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Metrics.cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = false

        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.alignment = .left
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setAccessibilityElement(false)

        clearButton.isBordered = false
        clearButton.imagePosition = .imageOnly
        clearButton.image = NSImage(
            systemSymbolName: "xmark.circle.fill",
            accessibilityDescription: L10n.Settings.clearShortcut()
        )?.withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
        clearButton.contentTintColor = .tertiaryLabelColor
        clearButton.toolTip = L10n.Settings.clearShortcut()
        clearButton.setAccessibilityLabel(L10n.Settings.clearShortcut())
        clearButton.target = self
        clearButton.action = #selector(clearClicked)
        clearButton.translatesAutoresizingMaskIntoConstraints = false
        clearButton.isHidden = true

        addSubview(label)
        addSubview(clearButton)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)

        labelTrailingToButton = label.trailingAnchor.constraint(
            equalTo: clearButton.leadingAnchor,
            constant: -Metrics.labelSpacing
        )
        labelTrailingToEdge = label.trailingAnchor.constraint(
            equalTo: trailingAnchor,
            constant: -Metrics.horizontalPadding
        )
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Metrics.height),
            widthAnchor.constraint(equalToConstant: Metrics.width),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Metrics.horizontalPadding),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            labelTrailingToEdge,
            clearButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Metrics.clearButtonTrailing),
            clearButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            clearButton.widthAnchor.constraint(equalToConstant: Metrics.clearButtonSize),
            clearButton.heightAnchor.constraint(equalToConstant: Metrics.clearButtonSize)
        ])

        setAccessibilityRole(.button)
        updateDisplay()
    }

    required init?(coder: NSCoder) { nil }

    isolated deinit {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        if let windowObserver {
            NotificationCenter.default.removeObserver(windowObserver)
        }
    }

    // MARK: NSControl / NSView overrides

    override var acceptsFirstResponder: Bool { true }

    override var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            if !isEnabled {
                endRecording(notify: false)
            }
            clearButton.isEnabled = isEnabled
            window?.invalidateCursorRects(for: self)
            updateDisplay()
        }
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            if isRecording {
                // Blue focus ring while capturing the combination.
                layer?.backgroundColor = NSColor.systemBlue.withAlphaComponent(dark ? 0.22 : 0.12).cgColor
                layer?.borderWidth = 1.5
                layer?.borderColor = NSColor.systemBlue.cgColor
                layer?.shadowColor = NSColor.systemBlue.cgColor
                layer?.shadowOpacity = dark ? 0.65 : 0.4
                layer?.shadowRadius = 3
                layer?.shadowOffset = .zero
            } else {
                let hoverBoost: CGFloat = isHovered && isEnabled ? 0.04 : 0
                layer?.backgroundColor = (dark ? NSColor.white : NSColor.black)
                    .withAlphaComponent((dark ? 0.08 : 0.05) + hoverBoost).cgColor
                layer?.borderWidth = 0.5
                layer?.borderColor = (dark ? NSColor.white : NSColor.black)
                    .withAlphaComponent(dark ? 0.16 : 0.13).cgColor
                layer?.shadowOpacity = 0
            }
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let windowObserver {
            NotificationCenter.default.removeObserver(windowObserver)
            self.windowObserver = nil
        }
        guard let window else {
            endRecording(notify: false)
            return
        }
        // Recording must never survive the Settings window losing key status.
        windowObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.endRecording(notify: false)
            }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
        needsDisplay = true
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isEnabled {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        beginRecording()
    }

    override func keyDown(with event: NSEvent) {
        // Space / Return start recording when the control already has keyboard focus.
        if isEnabled, !isRecording, (event.keyCode == 49 || event.keyCode == 36) {
            beginRecording()
            return
        }
        super.keyDown(with: event)
    }

    override func resignFirstResponder() -> Bool {
        endRecording(notify: false)
        return super.resignFirstResponder()
    }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        beginRecording()
        return true
    }

    // MARK: Recording

    func beginRecording() {
        guard isEnabled, !isRecording else { return }
        isRecording = true
        window?.makeFirstResponder(self)
        setMessage(nil)
        installKeyMonitor()
        updateDisplay()
        onRecordingChanged?(true)
    }

    /// Cancels an in-progress recording without touching the current binding.
    func cancelRecording() {
        endRecording(notify: true)
    }

    private func endRecording(notify: Bool) {
        guard isRecording else { return }
        isRecording = false
        removeKeyMonitor()
        updateDisplay()
        // Report the state change *before* `onCancel` so the host already knows capture ended
        // and may refresh its state.
        onRecordingChanged?(false)
        if notify {
            onCancel?()
        }
    }

    /// Carries `NSEvent` across the `@Sendable` local-monitor boundary. AppKit documents local
    /// event monitors as running on the main thread only, so the unchecked conformance is sound.
    private struct EventBox: @unchecked Sendable {
        let event: NSEvent
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            let box = EventBox(event: event)
            let result: EventBox? = MainActor.assumeIsolated {
                guard let self, self.isRecording else { return box }
                return self.handleRecordingKeyDown(box.event).map { EventBox(event: $0) }
            }
            return result?.event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    /// Returns `nil` to swallow the event while the combination is being recorded.
    private func handleRecordingKeyDown(_ event: NSEvent) -> NSEvent? {
        // Events aimed at another window of this app (an alert sheet…) must pass through.
        if let eventWindow = event.window, eventWindow !== window {
            return event
        }
        let keyCode = event.keyCode
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])

        if keyCode == 53 { // Esc cancels
            endRecording(notify: true)
            return nil
        }
        if (keyCode == 51 || keyCode == 117), flags.isEmpty { // ⌫ / ⌦ clears
            endRecording(notify: false)
            onClear?()
            return nil
        }
        if Self.modifierKeyCodes.contains(keyCode) {
            // A modifier press alone is never a valid shortcut.
            return nil
        }

        let candidate = HotKeyBinding(
            keyCode: UInt32(keyCode),
            carbonModifiers: Self.carbonModifiers(from: flags)
        )
        if let reason = candidate.invalidReason {
            let message = Self.message(for: reason)
            reject(message: message)
            return nil
        }
        if let message = onCommit?(candidate) {
            reject(message: message)
            return nil
        }
        endRecording(notify: false)
        return nil
    }

    private func reject(message: String) {
        setMessage(message)
        shake()
    }

    private func setMessage(_ message: String?) {
        onMessage?(message)
    }

    @objc private func clearClicked() {
        guard isEnabled else { return }
        endRecording(notify: false)
        onClear?()
    }

    // MARK: Appearance

    func shake() {
        guard let layer else { return }
        let animation = CAKeyframeAnimation(keyPath: "transform.translation.x")
        animation.values = [0, -4, 4, -3, 3, -1.5, 0]
        animation.keyTimes = [0, 0.15, 0.35, 0.55, 0.75, 0.9, 1]
        animation.duration = 0.32
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(animation, forKey: "shortcutRecorderShake")
    }

    private func updateDisplay() {
        if isRecording {
            label.stringValue = L10n.Settings.recordingShortcut()
            label.textColor = .labelColor
        } else if let binding {
            label.stringValue = binding.displayName
            label.textColor = isEnabled ? .labelColor : .tertiaryLabelColor
        } else {
            label.stringValue = L10n.Settings.noShortcut()
            label.textColor = .tertiaryLabelColor
        }
        updateClearButtonVisibility()
        setAccessibilityValue(label.stringValue)
        needsDisplay = true
    }

    /// The clear button only exists while an enabled, idle control shows a binding. When it is
    /// hidden, the label reclaims the whole width so "Press shortcut…" / "请按下快捷键…" never
    /// truncate into a dead slot.
    private func updateClearButtonVisibility() {
        let shows = binding != nil && !isRecording && isEnabled
        guard shows != isClearButtonVisible else { return }
        isClearButtonVisible = shows
        clearButton.isHidden = !shows
        labelTrailingToButton.isActive = false
        labelTrailingToEdge.isActive = false
        (shows ? labelTrailingToButton : labelTrailingToEdge).isActive = true
    }

    // MARK: Conversion helpers

    private static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= HotKeyModifiers.command }
        if flags.contains(.option) { result |= HotKeyModifiers.option }
        if flags.contains(.control) { result |= HotKeyModifiers.control }
        if flags.contains(.shift) { result |= HotKeyModifiers.shift }
        return result
    }

    private static func message(for reason: HotKeyBinding.InvalidReason) -> String {
        switch reason {
        case .bareKey, .shiftOnly:
            L10n.Settings.shortcutNeedsModifier()
        }
    }
}
