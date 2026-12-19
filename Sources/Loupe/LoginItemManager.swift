import Foundation
import LoupeCore
import ServiceManagement

struct LoginItemError: LocalizedError {
    let underlying: Error

    var errorDescription: String? {
        let nsError = underlying as NSError
        let isPermissionDomain = nsError.domain == NSPOSIXErrorDomain
            || nsError.domain == NSOSStatusErrorDomain
            || nsError.domain == "SMAppServiceErrorDomain"
            || nsError.domain.localizedCaseInsensitiveContains("ServiceManagement")
        if (isPermissionDomain && nsError.code == Int(EPERM))
            || nsError.localizedDescription.localizedCaseInsensitiveContains("not permitted")
            || nsError.localizedDescription.contains("不允许") {
            return L10n.LoginItem.permissionDenied()
        }
        return underlying.localizedDescription
    }
}

enum LoginItemManager {
    static func fetchStatus() async -> SMAppService.Status {
        await Task.detached(priority: .userInitiated) {
            SMAppService.mainApp.status
        }.value
    }

    static func setEnabled(_ enabled: Bool) async throws -> SMAppService.Status {
        do {
            if enabled {
                try await Task.detached(priority: .userInitiated) {
                    let current = SMAppService.mainApp.status
                    if current != .enabled && current != .requiresApproval {
                        try SMAppService.mainApp.register()
                    }
                }.value
            } else {
                let current = await fetchStatus()
                if current != .notRegistered {
                    try await SMAppService.mainApp.unregister()
                }
            }
        } catch {
            throw LoginItemError(underlying: error)
        }
        return await fetchStatus()
    }
}
