// PopoverView.swift
// VIEW (excluded from the coverage gate): the menu-bar popover — presets and a
// custom duration when idle; a live countdown with Stop / Extend when awake.

import SwiftUI

struct PopoverView: View {
    @ObservedObject var model: AppViewModel
    @State private var customMinutes = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Divider()
            if model.isActive {
                activeSection
            } else {
                idleSection
            }
            if case .available(let version, _) = model.updateState {
                updateBanner(version)
            }
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 300)
    }

    private func updateBanner(_ version: String) -> some View {
        Button {
            model.installLatestUpdate()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.circle.fill")
                Text("Update to \(version)")
                Spacer()
                Text("Install").foregroundStyle(.secondary)
            }
            .font(.callout)
        }
        .buttonStyle(.plain)
        .padding(8)
        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: model.menuSymbol)
                .font(.title3)
                .foregroundStyle(model.isActive ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text("NoDoze")
                    .font(.headline)
                Text(model.isActive ? statusLine : "Your Mac will sleep normally")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var statusLine: String {
        if model.isTimed {
            return "Awake for \(model.countdownClock)"
        }
        return "Awake indefinitely"
    }

    private var activeSection: some View {
        VStack(spacing: 12) {
            if model.isTimed {
                Text(model.countdownClock)
                    .font(.system(size: 40, weight: .semibold, design: .rounded).monospacedDigit())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                HStack {
                    ForEach([15, 30, 60], id: \.self) { minutes in
                        Button("+\(minutes)m") { model.extend(minutes: minutes) }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity)
                    }
                }
            } else {
                Image(systemName: "infinity")
                    .font(.system(size: 36, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
            Button(role: .destructive) {
                model.stop()
            } label: {
                Label("Stop", systemImage: "stop.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var idleSection: some View {
        VStack(spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
                ForEach(Preset.timedPresets, id: \.self) { preset in
                    Button(preset.label) { model.activate(preset) }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity)
                }
            }
            Button {
                model.activateIndefinite()
            } label: {
                Label("Keep awake indefinitely", systemImage: "infinity").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            HStack(spacing: 6) {
                TextField("Custom min", text: $customMinutes)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                Button("Start") {
                    if let minutes = Int(customMinutes) {
                        model.activateCustom(minutes: minutes)
                        customMinutes = ""
                    }
                }
                .buttonStyle(.bordered)
                .disabled(Int(customMinutes) == nil)
                Spacer()
            }
        }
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
    }
}
