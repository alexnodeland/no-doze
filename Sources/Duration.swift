// Duration.swift
// The centralized duration-clamp boundary (ADR 0004 logic; C4 fix).
// `<= 0` durations become `nil` (a no-op) so activate/extend/URL all agree.
// In coverage. Imports only Foundation.

import Foundation

enum Duration {
    /// A hard ceiling on any single session (24 hours), to keep `-t` sane.
    static let maxSeconds = 24 * 60 * 60

    /// Clamp a requested duration. `<= 0` → `nil` (no-op); otherwise capped at `maxSeconds`.
    static func clamp(_ seconds: Int) -> Int? {
        guard seconds > 0 else { return nil }
        return min(seconds, maxSeconds)
    }

    /// Cap a value at `maxSeconds` (never negative).
    static func cap(_ seconds: Int) -> Int {
        if seconds < 0 {
            return 0
        }
        return min(seconds, maxSeconds)
    }

    /// Overflow-safe addition of two non-negative second counts, capped at `maxSeconds`.
    static func add(_ lhs: Int, _ rhs: Int) -> Int {
        let sum = lhs.addingReportingOverflow(rhs)
        if sum.overflow {
            return maxSeconds
        }
        return cap(sum.partialValue)
    }

    /// Overflow-safe minutes → clamped seconds. Arithmetic overflow → `nil` (no-op);
    /// `<= 0` → `nil`; otherwise capped at `maxSeconds`.
    static func minutesToSeconds(_ minutes: Int) -> Int? {
        let product = minutes.multipliedReportingOverflow(by: 60)
        if product.overflow {
            return nil
        }
        return clamp(product.partialValue)
    }
}
