// LoginItem.swift
// IO-SHIM (excluded from the coverage gate): wraps SMAppService.mainApp. The raw
// status is mapped 1:1 to LoginItemRawStatus; the *meaning* of that status is
// decided by the pure LoginItemStatus.resolve (ADR 0008).

import Foundation
import ServiceManagement

final class LoginItem: LoginItemControlling {
    var rawStatus: LoginItemRawStatus {
        switch SMAppService.mainApp.status {
        case .enabled: return .enabled
        case .notRegistered: return .notRegistered
        case .requiresApproval: return .requiresApproval
        case .notFound: return .notFound
        @unknown default: return .notRegistered
        }
    }

    func register() throws {
        try SMAppService.mainApp.register()
    }

    func unregister() throws {
        try SMAppService.mainApp.unregister()
    }
}
