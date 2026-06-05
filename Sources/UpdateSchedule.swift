// UpdateSchedule.swift
// Pure decision: is an automatic update check due? Based on the last-check
// timestamp and a daily interval. In coverage. Imports only Foundation.

import Foundation

enum UpdateSchedule {
    static let dailyInterval: TimeInterval = 24 * 60 * 60

    /// True if no check has run yet, or at least `interval` has elapsed since the last.
    static func isCheckDue(lastCheck: Date?, now: Date, interval: TimeInterval = dailyInterval) -> Bool {
        guard let lastCheck else {
            return true
        }
        return now.timeIntervalSince(lastCheck) >= interval
    }
}
