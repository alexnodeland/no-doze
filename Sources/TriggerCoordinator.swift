// TriggerCoordinator.swift
// Pure interaction model between automatic triggers and manual control (ADR 0016).
//
// Triggers drive the existing SessionController via ordinary activate/deactivate;
// this coordinator decides *when*, and resolves the manual-vs-trigger conflict:
//   - A trigger only starts a session when nothing is active.
//   - A trigger only stops the session it started (`triggerHeld`), never a manual one.
//   - If the user manually stops while a trigger still demands awake, re-activation
//     is `suppressed` until the demand clears (so "stop" actually stops).
// In coverage. Imports only Foundation.

import Foundation

enum TriggerAction: Equatable {
    case none
    case activate
    case deactivate
}

final class TriggerCoordinator {
    private(set) var triggerHeld = false
    private(set) var suppressed = false

    /// React to the trigger demand changing (or being re-evaluated). `isActive` is
    /// whether the SessionController currently holds a session.
    func demandChanged(demand: Bool, isActive: Bool) -> TriggerAction {
        if demand {
            if suppressed {
                return .none
            }
            if isActive {
                return .none
            }
            triggerHeld = true
            return .activate
        }
        suppressed = false
        if triggerHeld {
            triggerHeld = false
            return .deactivate
        }
        return .none
    }

    /// The user manually started a session — it is now manually held.
    func manualActivated() {
        triggerHeld = false
        suppressed = false
    }

    /// The user manually stopped. If a trigger still demands awake, suppress
    /// re-activation until that demand clears.
    func manualDeactivated(demand: Bool) {
        triggerHeld = false
        suppressed = demand
    }
}
