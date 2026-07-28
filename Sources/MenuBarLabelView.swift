// MenuBarLabelView.swift
// VIEW (excluded from the coverage gate): the menu-bar item — an empty cup when
// idle, a filled cup when awake, with a coarse countdown for timed sessions.

import SwiftUI

struct MenuBarLabelView: View {
    @ObservedObject var model: AppViewModel

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: model.menuSymbol)
            if let text = model.menuText {
                Text(text)
                    .font(.caption2.monospacedDigit())
            }
        }
        .accessibilityLabel(accessibilityText)
    }

    /// VoiceOver gets the countdown a sighted user reads off the menu bar, not just
    /// "awake" — spelled out, because "2h05m" does not read well.
    private var accessibilityText: String {
        guard model.isActive else {
            return "NoDoze: off"
        }
        guard model.isTimed else {
            return "NoDoze: awake indefinitely"
        }
        return "NoDoze: awake, \(DurationFormatter.spokenRemaining(model.remainingSeconds)) remaining"
    }
}
