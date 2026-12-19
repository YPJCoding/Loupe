import AppKit
import Carbon
import LoupeCore

@MainActor
final class HotKeyManager {
    struct RegistrationError: LocalizedError {
        let status: OSStatus

        var errorDescription: String? {
            status == eventHotKeyExistsErr
                ? L10n.HotKey.alreadyInUse()
                : L10n.HotKey.registrationFailed(status: status)
        }
    }

    private final class CallbackBox {
        weak var manager: HotKeyManager?

        init(manager: HotKeyManager) {
            self.manager = manager
        }
    }

    nonisolated private static let signature: OSType = 0x4C4F5550 // LOUP
    private var handler: EventHandlerRef?
    private var callbackBox: Unmanaged<CallbackBox>?
    private var registration: (reference: EventHotKeyRef, id: UInt32, preset: HotKeyPreset)?
    var activePreset: HotKeyPreset? { registration?.preset }
    var lastError: Error?
    var onPress: (() -> Void)?

    isolated deinit { stop() }

    func apply(_ preset: HotKeyPreset) throws {
        let id = preset.stableID
        if registration?.id == id {
            lastError = nil
            return
        }

        let installedFreshHandler = handler == nil
        try installHandlerIfNeeded()
        do {
            let reference = try register(preset, id: id)
            if let registration {
                let status = UnregisterEventHotKey(registration.reference)
                guard status == noErr else {
                    UnregisterEventHotKey(reference)
                    throw RegistrationError(status: status)
                }
            }
            registration = (reference, id, preset)
            lastError = nil
        } catch {
            if installedFreshHandler, registration == nil {
                removeHandler()
            }
            lastError = error
            throw error
        }
    }

    func stop() {
        if let registration { UnregisterEventHotKey(registration.reference) }
        registration = nil
        removeHandler()
    }

    private func removeHandler() {
        if let handler {
            let status = RemoveEventHandler(handler)
            self.handler = nil
            if status == noErr {
                callbackBox?.release()
            }
            callbackBox = nil
        } else {
            callbackBox?.release()
            callbackBox = nil
        }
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
                guard let manager = box.manager, manager.registration?.id == id else {
                    return OSStatus(eventNotHandledErr)
                }
                manager.onPress?()
                return noErr
            }
        }, 1, &type, retainedBox.toOpaque(), &installedHandler)
        guard status == noErr, let installedHandler else {
            retainedBox.release()
            throw RegistrationError(status: status == noErr ? OSStatus(eventInternalErr) : status)
        }
        callbackBox = retainedBox
        handler = installedHandler
    }

    private func register(_ preset: HotKeyPreset, id: UInt32) throws -> EventHotKeyRef {
        if systemShortcutIsEnabled(for: preset) {
            throw RegistrationError(status: OSStatus(eventHotKeyExistsErr))
        }
        let identifier = EventHotKeyID(signature: Self.signature, id: id)
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            preset.keyCode, preset.modifiers, identifier, GetApplicationEventTarget(), 0, &reference
        )
        guard status == noErr, let reference else {
            throw RegistrationError(status: status == noErr ? OSStatus(eventInternalErr) : status)
        }
        return reference
    }

    private func systemShortcutIsEnabled(for preset: HotKeyPreset) -> Bool {
        // Query cfprefsd directly so recent System Settings changes are reflected immediately.
        let domain = "com.apple.symbolichotkeys" as CFString
        let key = "AppleSymbolicHotKeys" as CFString
        CFPreferencesAppSynchronize(domain)
        let rawEntries = CFPreferencesCopyAppValue(key, domain) as? [String: Any]
        return SymbolicHotKeyParser.hasConflict(for: preset, in: rawEntries)
    }
}
