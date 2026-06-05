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
        .accessibilityLabel(model.isActive ? "NoDoze: awake" : "NoDoze: off")
    }
}
