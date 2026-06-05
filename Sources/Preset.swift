// Preset.swift
// The fixed v1 duration presets and a validated custom duration.
// In coverage. Imports only Foundation.

import Foundation

/// A menu choice: a fixed preset, an indefinite session, or a custom minutes value.
enum Preset: Equatable, CaseIterable {
    case fiveMinutes
    case tenMinutes
    case fifteenMinutes
    case thirtyMinutes
    case oneHour
    case twoHours
    case fourHours
    case indefinite

    /// The duration in seconds, or `nil` for `.indefinite`.
    var seconds: Int? {
        switch self {
        case .fiveMinutes: return 5 * 60
        case .tenMinutes: return 10 * 60
        case .fifteenMinutes: return 15 * 60
        case .thirtyMinutes: return 30 * 60
        case .oneHour: return 60 * 60
        case .twoHours: return 2 * 60 * 60
        case .fourHours: return 4 * 60 * 60
        case .indefinite: return nil
        }
    }

    /// A human-readable label.
    var label: String {
        switch self {
        case .fiveMinutes: return "5 minutes"
        case .tenMinutes: return "10 minutes"
        case .fifteenMinutes: return "15 minutes"
        case .thirtyMinutes: return "30 minutes"
        case .oneHour: return "1 hour"
        case .twoHours: return "2 hours"
        case .fourHours: return "4 hours"
        case .indefinite: return "Indefinitely"
        }
    }

    /// The `AwakeMode` this preset activates.
    var mode: AwakeMode {
        if let seconds {
            return .timed(seconds: seconds)
        }
        return .indefinite
    }

    /// The timed presets in display order (excludes `.indefinite`).
    static let timedPresets: [Preset] = [
        .fiveMinutes, .tenMinutes, .fifteenMinutes, .thirtyMinutes, .oneHour, .twoHours, .fourHours,
    ]

    /// Validate a custom duration in *minutes*, returning seconds or `nil` if non-positive/overflowing.
    static func customMinutes(_ minutes: Int) -> Int? {
        Duration.minutesToSeconds(minutes)
    }
}
