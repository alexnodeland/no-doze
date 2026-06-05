// TriggerPolicy.swift
// Pure decision: given the watched apps + currently-running apps + the external-
// display setting/state, should NoDoze hold the Mac awake automatically?
// In coverage. Imports only Foundation.

import Foundation

struct TriggerConditions: Equatable {
    let watchedApps: Set<String>
    let runningApps: Set<String>
    let triggerOnExternalDisplay: Bool
    let externalDisplayConnected: Bool
}

enum TriggerPolicy {
    /// True if any watched app is running, or an external display is connected
    /// while that trigger is enabled.
    static func shouldHoldAwake(_ conditions: TriggerConditions) -> Bool {
        if !conditions.watchedApps.isDisjoint(with: conditions.runningApps) {
            return true
        }
        if conditions.triggerOnExternalDisplay && conditions.externalDisplayConnected {
            return true
        }
        return false
    }
}
