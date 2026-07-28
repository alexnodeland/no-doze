// UpdateSchedule.swift
// Pure decision: is an automatic update check due? Based on the last-check
// timestamp and a daily interval. In coverage. Imports only Foundation.

import Foundation

/// What prompted an update check. The distinction matters at the network layer:
/// GitHub serves the releases endpoint with `cache-control: max-age=60`, so a
/// second request inside a minute is answered from `URLSession`'s cache without
/// touching the network. That is fine for the daily poll and wrong for a button —
/// a user who clicks "Check Now" is asking to look *now*, and a cached "up to
/// date" is indistinguishable from a broken button.
enum UpdateCheckTrigger: Equatable {
    /// The user pressed "Check Now".
    case user
    /// The daily automatic poll.
    case automatic

    /// Whether the request should ignore any locally cached response.
    var bypassesCache: Bool {
        self == .user
    }
}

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
