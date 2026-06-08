// DurationFormatter.swift
// Defensive countdown formatting. Negative inputs clamp to zero so the UI can
// never render "00:-5" (C9 fix). No DateComponentsFormatter (locale-fragile).
// In coverage. Imports only Foundation.

import Foundation

enum DurationFormatter {
    /// `mm:ss` under an hour, `h:mm:ss` at/over an hour. Negative → "00:00".
    static func secondsToClock(_ seconds: Int) -> String {
        let total = max(0, seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return "\(hours):\(pad(minutes)):\(pad(secs))"
        }
        return "\(pad(minutes)):\(pad(secs))"
    }

    /// A compact menu-bar label: "9m", "1h", "2h05m". Negative → "0m".
    static func coarseRemainingLabel(_ seconds: Int) -> String {
        let total = max(0, seconds)
        if total < 3600 {
            return "\(total / 60)m"
        }
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if minutes == 0 {
            return "\(hours)h"
        }
        return "\(hours)h\(pad(minutes))m"
    }

    /// A compact pill label from a *minutes* value: "5m", "45m", "1h", "1h45m".
    /// Negative → "0m".
    static func pillLabel(minutes: Int) -> String {
        let total = max(0, minutes)
        if total < 60 {
            return "\(total)m"
        }
        let hours = total / 60
        let mins = total % 60
        if mins == 0 {
            return "\(hours)h"
        }
        return "\(hours)h\(mins)m"
    }

    private static func pad(_ value: Int) -> String {
        String(format: "%02d", value)
    }
}
