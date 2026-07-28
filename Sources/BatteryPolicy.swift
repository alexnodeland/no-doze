// BatteryPolicy.swift
// Pure low-battery auto-off decisions with hysteresis (ADR 0014; C11 fix).
// In coverage. Imports only Foundation.

import Foundation

extension BatterySnapshot {
    /// Build a snapshot from the raw IOKit power-source fields.
    ///
    /// This is arithmetic and edge-case handling — a zero or missing maximum
    /// capacity must not divide by zero, and an over-100% reading (which real
    /// batteries do report while charging) must not escape as a percentage the
    /// threshold comparison has never seen. It lived in the `PowerObserver` shim,
    /// where the project's own zero-branch rule says it should not.
    static func fromPowerSource(capacity: Int?, maximum: Int?, powerSourceState: String?, acValue: String) -> BatterySnapshot {
        let maxCapacity = maximum ?? 100
        guard maxCapacity > 0 else {
            return BatterySnapshot(isPresent: true, isCharging: powerSourceState == acValue, percent: 0)
        }
        let raw = (capacity ?? 0) * 100 / maxCapacity
        let percent = min(100, max(0, raw))
        return BatterySnapshot(isPresent: true, isCharging: powerSourceState == acValue, percent: percent)
    }

    /// No battery could be read at all — treated as "not on battery", so the
    /// auto-off policy never fires on a desktop Mac.
    static let absent = BatterySnapshot(isPresent: false, isCharging: false, percent: 0)
}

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
