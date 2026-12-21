import AppKit
import Carbon
import LoupeCore

/// Stable routing identifier for each independently registered global hot key.
///
/// The raw values are part of the Carbon `EventHotKeyID.id` and must stay stable.
enum HotKeyActionID: UInt32, Hashable, CaseIterable, Sendable {
    case launcher = 1
    case clipboard = 2
}

/// Registers Loupe's global hot keys (`launcher` + `clipboard`) with Carbon, routes presses to
/// the matching ``HotKeyActionID`` and re-registers **transactionally**: the replacement is
/// registered first and the previous binding is only unregistered once the new one is live, so a
/// failure (system shortcut conflict, combination owned by another app, …) always keeps the old
/// binding working.
@MainActor
final class HotKeyManager {
    enum RegistrationError: LocalizedError, Equatable {
        /// Another app (or the system) already owns the key combination.
        case alreadyInUse
        /// The combination collides with an enabled macOS symbolic (system) shortcut.
        case systemShortcut
        /// The combination is already registered for a different Loupe action.
        case duplicateBinding(HotKeyActionID)
        /// Carbon returned an unexpected status.
        case carbonFailure(OSStatus)

        var errorDescription: String? {
            switch self {
            case .alreadyInUse, .systemShortcut:
                L10n.HotKey.alreadyInUse()
            case .duplicateBinding(.clipboard):
                L10n.Settings.shortcutConflictClipboard()
            case .duplicateBinding(.launcher):
                L10n.Settings.shortcutConflictLauncher()
            case let .carbonFailure(status):
                L10n.HotKey.registrationFailed(status: status)
            }
        }
    }

    private final class CallbackBox {
        weak var manager: HotKeyManager?

        init(manager: HotKeyManager) {
            self.manager = manager
        }
    }

    private struct Registration {
        let reference: EventHotKeyRef
        let binding: HotKeyBinding
    }

    nonisolated private static let signature: OSType = 0x4C4F5550 // LOUP

    private var handler: EventHandlerRef?
    private var callbackBox: Unmanaged<CallbackBox>?
    private var registrations: [HotKeyActionID: Registration] = [:]
    private var errors: [HotKeyActionID: Error] = [:]

    /// Invoked on the main actor with the action whose combination was pressed.
    var onPress: ((HotKeyActionID) -> Void)?

    /// Registration error of the most recent launcher (search) attempt.
    var lastError: Error? { errors[.launcher] }

    isolated deinit { stop() }

    func error(for action: HotKeyActionID) -> Error? {
        errors[action]
    }

    func activeBinding(for action: HotKeyActionID) -> HotKeyBinding? {
        registrations[action]?.binding
    }

    // MARK: - Applying

    /// Registers (or clears, when `nil`) the launcher hot key transactionally. On failure the
    /// previously registered binding stays active and `lastError` explains why.
    func applyLauncher(_ binding: HotKeyBinding?) throws {
        guard let binding else {
            clear(.launcher)
            return
        }
        try apply(binding, for: .launcher)
    }

    /// Registers (or clears, when `nil`) the clipboard hot key transactionally.
    func applyClipboard(_ binding: HotKeyBinding?) throws {
        guard let binding else {
            clear(.clipboard)
            return
        }
        try apply(binding, for: .clipboard)
    }

    /// Unregisters a single action without touching the others.
    func clear(_ action: HotKeyActionID) {
        if let registration = registrations.removeValue(forKey: action) {
            UnregisterEventHotKey(registration.reference)
        }
        errors.removeValue(forKey: action)
        if registrations.isEmpty {
            removeHandler()
        }
    }

    func stop() {
        for registration in registrations.values {
            UnregisterEventHotKey(registration.reference)
        }
        registrations.removeAll()
        removeHandler()
    }

    /// `true` when `binding` collides with an enabled macOS symbolic (system) shortcut.
    func systemConflict(for binding: HotKeyBinding) -> Bool {
        SymbolicHotKeyParser.hasConflict(for: binding, in: Self.symbolicHotKeyEntries())
    }

    // MARK: - Transactional registration

    private func apply(_ rawBinding: HotKeyBinding, for action: HotKeyActionID) throws {
        let binding = rawBinding.normalized

        if let existing = registrations[action], existing.binding.conflicts(with: binding) {
            errors.removeValue(forKey: action)
            return
        }

        // A combination must never be shared between Loupe's own actions: Carbon would only
        // deliver it to one of them (or reject it with an inconsistent status).
        for (otherAction, registration) in registrations where otherAction != action {
            if registration.binding.conflicts(with: binding) {
                let error = RegistrationError.duplicateBinding(otherAction)
                errors[action] = error
                throw error
            }
        }

        if systemConflict(for: binding) {
            let error = RegistrationError.systemShortcut
            errors[action] = error
            throw error
        }

        let installedFreshHandler = handler == nil
        do {
            try installHandlerIfNeeded()
            // 1. Register the replacement first so a failure leaves the old binding untouched.
            let reference = try register(binding, action: action)
            // 2. Only now tear down the previous registration of this action.
            if let previous = registrations[action] {
                let status = UnregisterEventHotKey(previous.reference)
                guard status == noErr else {
                    UnregisterEventHotKey(reference)
                    throw RegistrationError.carbonFailure(status)
                }
            }
            registrations[action] = Registration(reference: reference, binding: binding)
            errors.removeValue(forKey: action)
        } catch {
            if installedFreshHandler, registrations.isEmpty {
                removeHandler()
            }
            errors[action] = error
            throw error
        }
    }

    private func removeHandler() {
        guard let handler else {
            callbackBox?.release()
            callbackBox = nil
            return
        }
        let status = RemoveEventHandler(handler)
        // Keep the handler reference when removal fails so a later attempt can retry instead of
        // leaking a live Carbon handler whose box we no longer track.
        guard status == noErr else { return }
        self.handler = nil
        callbackBox?.release()
        callbackBox = nil
    }

    private func installHandlerIfNeeded() throws {
        guard handler == nil else { return }
        let retainedBox = Unmanaged.passRetained(CallbackBox(manager: self))
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        var installedHandler: EventHandlerRef?
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID()
            let status = GetEventParameter(
                event, OSType(kEventParamDirectObject), OSType(typeEventHotKeyID), nil,
                MemoryLayout<EventHotKeyID>.size, nil, &identifier
            )
            guard status == noErr, identifier.signature == HotKeyManager.signature else {
                return OSStatus(eventNotHandledErr)
            }
            let id = identifier.id
            // Carbon delivers application target events on the main event loop.
            return MainActor.assumeIsolated {
                let box = Unmanaged<CallbackBox>.fromOpaque(context).takeUnretainedValue()
                guard let manager = box.manager,
                      let action = HotKeyActionID(rawValue: id),
                      manager.registrations[action] != nil else {
                    return OSStatus(eventNotHandledErr)
                }
                manager.onPress?(action)
                return noErr
            }
        }, 1, &type, retainedBox.toOpaque(), &installedHandler)
        guard status == noErr, let installedHandler else {
            retainedBox.release()
            throw RegistrationError.carbonFailure(status == noErr ? OSStatus(eventInternalErr) : status)
        }
        callbackBox = retainedBox
        handler = installedHandler
    }

    private func register(_ binding: HotKeyBinding, action: HotKeyActionID) throws -> EventHotKeyRef {
        let identifier = EventHotKeyID(signature: Self.signature, id: action.rawValue)
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            binding.keyCode, binding.carbonModifiers, identifier, GetApplicationEventTarget(), 0, &reference
        )
        guard status == noErr, let reference else {
            if status == eventHotKeyExistsErr {
                throw RegistrationError.alreadyInUse
            }
            throw RegistrationError.carbonFailure(status == noErr ? OSStatus(eventInternalErr) : status)
        }
        return reference
    }

    /// Reads `AppleSymbolicHotKeys` straight from cfprefsd so System Settings changes are
    /// reflected immediately.
    private static func symbolicHotKeyEntries() -> [String: Any]? {
        let domain = "com.apple.symbolichotkeys" as CFString
        let key = "AppleSymbolicHotKeys" as CFString
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue(key, domain) as? [String: Any]
    }
}
