// SessionDisplay.swift
// Pure presentation decisions: what the menu bar shows for a given session state,
// and what VoiceOver says about it. In coverage. Imports only Foundation.
//
// These are small, but they are decisions with edge cases (when is the countdown
// suppressed? what does an indefinite session announce?), and they were previously
// spread across the view model and two view bodies where nothing could test them.

import Foundation

/// The state flags a view needs, derived from the session state.
struct SessionDisplay: Equatable {
    let isActive: Bool
    let isTimed: Bool
    /// True when the view should clear any remaining-time it is holding — an idle
    /// session has no countdown, including after a start failure.
    let clearsRemaining: Bool

    static func from(_ state: AwakeState) -> SessionDisplay {
        switch state {
        case .idle:
            return SessionDisplay(isActive: false, isTimed: false, clearsRemaining: true)
        case .awakeIndefinite:
            return SessionDisplay(isActive: true, isTimed: false, clearsRemaining: false)
        case .awakeUntil:
            return SessionDisplay(isActive: true, isTimed: true, clearsRemaining: false)
        }
    }
}

/// The menu-bar item's contents.
enum MenuBarPresentation {
    static let activeSymbol = "cup.and.saucer.fill"
    static let idleSymbol = "cup.and.saucer"

    /// A filled cup while awake, an empty one otherwise.
    static func symbolName(isActive: Bool) -> String {
        isActive ? activeSymbol : idleSymbol
    }

    /// The coarse countdown beside the glyph — only for a timed session, so an
    /// indefinite one does not imply a deadline it does not have.
    static func text(isActive: Bool, isTimed: Bool, remainingSeconds: Int) -> String? {
        guard isActive, isTimed else {
            return nil
        }
        return DurationFormatter.coarseRemainingLabel(remainingSeconds)
    }

    /// What VoiceOver announces. Sighted users read the countdown off the menu bar,
    /// so a spoken form of it belongs here rather than a bare "awake".
    static func accessibilityLabel(isActive: Bool, isTimed: Bool, remainingSeconds: Int) -> String {
        guard isActive else {
            return "NoDoze: off"
        }
        guard isTimed else {
            return "NoDoze: awake indefinitely"
        }
        return "NoDoze: awake, \(DurationFormatter.spokenRemaining(remainingSeconds)) remaining"
    }
}
