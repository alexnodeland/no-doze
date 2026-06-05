// LoginItemStatus.swift
// Pure mapping of SMAppService status + a thin coordinator over the login-item
// port so the revert-on-failure logic is testable (ADR 0008; C8 fix). In coverage.

import Foundation

/// The resolved, UI-facing meaning of a raw login-item status.
struct LoginItemStatus: Equatable {
    let isEnabled: Bool
    /// User must approve in System Settings → General → Login Items.
    let needsApproval: Bool
    /// The app isn't where macOS expects it (e.g. not in /Applications).
    let notFound: Bool

    static func resolve(_ raw: LoginItemRawStatus) -> LoginItemStatus {
        switch raw {
        case .enabled:
            return LoginItemStatus(isEnabled: true, needsApproval: false, notFound: false)
        case .notRegistered:
            return LoginItemStatus(isEnabled: false, needsApproval: false, notFound: false)
        case .requiresApproval:
            return LoginItemStatus(isEnabled: false, needsApproval: true, notFound: false)
        case .notFound:
            return LoginItemStatus(isEnabled: false, needsApproval: false, notFound: true)
        }
    }
}

enum LoginItemCoordinator {
    /// Attempt to enable/disable launch-at-login. Any thrown error is swallowed;
    /// the returned status is resolved from the port afterward, so the UI toggle
    /// reverts to reality on failure.
    static func apply(enabled: Bool, to item: LoginItemControlling) -> LoginItemStatus {
        _ = Result(catching: {
            if enabled {
                try item.register()
            } else {
                try item.unregister()
            }
        })
        return LoginItemStatus.resolve(item.rawStatus)
    }
}
