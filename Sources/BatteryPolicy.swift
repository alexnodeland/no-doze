// BatteryPolicy.swift
// Pure low-battery auto-off decisions with hysteresis (ADR 0014; C11 fix).
// In coverage. Imports only Foundation.

import Foundation

enum BatteryPolicy {
    /// Auto-off when running on a present battery at or below the threshold.
    /// Charging, absent, or above-threshold → no auto-off.
    static func shouldAutoOff(_ snapshot: BatterySnapshot, lowThreshold: Int) -> Bool {
        guard snapshot.isPresent, !snapshot.isCharging else {
            return false
        }
        return snapshot.percent <= lowThreshold
    }

    /// Re-arm auto-off only once the battery has clearly recovered: charging,
    /// absent, or strictly above `lowThreshold + margin`. The margin prevents
    /// flapping at the threshold (e.g. 19 → 20 → 19).
    static func shouldRearm(_ snapshot: BatterySnapshot, lowThreshold: Int, margin: Int) -> Bool {
        if !snapshot.isPresent {
            return true
        }
        if snapshot.isCharging {
            return true
        }
        return snapshot.percent > lowThreshold + margin
    }
}
