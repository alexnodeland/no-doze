// PopoverView.swift
// VIEW (excluded from the coverage gate): the menu-bar popover. Idle shows a tight,
// menu-like list of durations (one click activates); active shows a focused
// countdown with Extend / Turn Off. Inspired by Caffeinated's one-glance simplicity,
// keeping NoDoze's live countdown.

import SwiftUI

struct PopoverView: View {
    @ObservedObject var model: AppViewModel
    @State private var showingCustom = false
    @State private var customMinutes = ""

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if model.isActive {
                activeSection
            } else {
                idleSection
            }
            if model.startFailed {
                Divider()
                startFailedRow
            }
            if case .available(let version, _) = model.updateState {
                Divider()
                updateRow(version)
            }
            Divider()
            footer
        }
        .frame(width: 250)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: model.menuSymbol)
                .font(.body)
                .foregroundStyle(model.isActive ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 0) {
                Text("NoDoze").font(.system(.body, design: .default).weight(.semibold))
                Text(model.isActive ? statusLine : "Sleeps normally")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private var statusLine: String {
        model.isTimed ? "Awake · \(model.countdownClock)" : "Awake indefinitely"
    }

    // MARK: - Active

    private var activeSection: some View {
        VStack(spacing: 10) {
            if model.isTimed {
                Text(model.countdownClock)
                    .font(.system(size: 38, weight: .semibold, design: .rounded).monospacedDigit())
                    .padding(.top, 4)
                    .accessibilityLabel("\(DurationFormatter.spokenRemaining(model.remainingSeconds)) remaining")
                HStack(spacing: 6) {
                    extendChip("+15m", minutes: 15)
                    extendChip("+30m", minutes: 30)
                    extendChip("+1h", minutes: 60)
                }
            } else {
                Image(systemName: "infinity")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.vertical, 10)
            }
            Button(role: .destructive) {
                model.stop()
            } label: {
                Label("Turn Off", systemImage: "power").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
        }
        .padding(14)
    }

    private func extendChip(_ label: String, minutes: Int) -> some View {
        Button(label) { model.extend(minutes: minutes) }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Add \(DurationFormatter.spokenMinutes(minutes))")
    }

    // MARK: - Idle

    private var idleSection: some View {
        VStack(spacing: 10) {
            Button {
                model.activateIndefinite()
            } label: {
                Label("Keep awake indefinitely", systemImage: "infinity").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            if model.presetMinutes.isEmpty {
                Text("No quick durations — add some in Settings")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 2)
            } else {
                CenteredFlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(model.presetMinutes, id: \.self) { minutes in
                        PillButton(
                            label: DurationFormatter.pillLabel(minutes: minutes),
                            spoken: DurationFormatter.spokenMinutes(minutes)
                        ) {
                            model.activateCustom(minutes: minutes)
                        }
                    }
                }
            }

            customRow
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    @ViewBuilder private var customRow: some View {
        if showingCustom {
            HStack(spacing: 6) {
                TextField("Minutes", text: $customMinutes)
                    .textFieldStyle(.roundedBorder)
                Button("Start") {
                    if let minutes = Int(customMinutes) {
                        model.activateCustom(minutes: minutes)
                        customMinutes = ""
                        showingCustom = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(Int(customMinutes) == nil)
            }
        } else {
            Button {
                showingCustom = true
            } label: {
                Label("Custom duration\u{2026}", systemImage: "slider.horizontal.3")
                    .font(.callout)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Start failure

    /// A failed start-confirmation (ADR 0013) used to be invisible: the click did
    /// nothing and the cup stayed empty with no explanation.
    private var startFailedRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text("Couldn\u{2019}t start caffeinate. Try again.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }

    // MARK: - Update + footer

    private func updateRow(_ version: String) -> some View {
        MenuRow(title: "Update to \(version)", trailing: "Install", systemImage: "arrow.down.circle.fill", prominent: true) {
            model.installLatestUpdate()
        }
        .padding(.vertical, 2)
    }

    private var footer: some View {
        HStack {
            SettingsLink {
                Label("Settings", systemImage: "gearshape")
            }
            .buttonStyle(.plain)
            Spacer()
            Button("Quit") { model.quit() }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

// MARK: - PillButton

/// A compact, content-sized duration pill. Width follows the label ("5m" vs
/// "1h45m"); the CenteredFlowLayout centers and wraps them.
private struct PillButton: View {
    let label: String
    /// The spoken form of `label` — "1h45m" is not something VoiceOver can read.
    let spoken: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.caption.weight(.medium).monospacedDigit())
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    hovering ? Color.accentColor.opacity(0.85) : Color.primary.opacity(0.07),
                    in: Capsule()
                )
                .foregroundStyle(hovering ? Color.white : .primary)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("Keep awake for \(spoken)")
    }
}

// MARK: - CenteredFlowLayout

/// Lays out content-sized subviews left-to-right, wrapping to new lines and
/// centering each line horizontally. Used for the preset pills (popover) and the
/// duration chips (settings).
struct CenteredFlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = computeRows(maxWidth: maxWidth, subviews: subviews)
        let contentWidth = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? contentWidth, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let rows = computeRows(maxWidth: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            var x = bounds.minX + (bounds.width - row.width) / 2
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !row.indices.isEmpty && row.width + spacing + size.width > maxWidth {
                rows.append(row)
                row = Row()
            }
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty {
            rows.append(row)
        }
        return rows
    }
}

// MARK: - MenuRow

/// A full-width, hover-highlighted menu-style row — the building block that makes
/// the idle popover read like a native menu (one click activates).
private struct MenuRow: View {
    let title: String
    var trailing: String?
    var systemImage: String?
    var prominent = false
    let action: () -> Void
    @State private var hovering = false

    init(title: String, trailing: String? = nil, systemImage: String? = nil, prominent: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.trailing = trailing
        self.systemImage = systemImage
        self.prominent = prominent
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .frame(width: 18)
                        .foregroundStyle(prominent ? Color.accentColor : .secondary)
                }
                Text(title)
                    .foregroundStyle(prominent ? Color.accentColor : .primary)
                    .fontWeight(prominent ? .medium : .regular)
                Spacer()
                if let trailing {
                    Text(trailing)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(hovering ? Color.primary.opacity(0.08) : .clear)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
