// SettingsView.swift
// VIEW (excluded from the coverage gate): the settings window. State mirrors the
// Settings model and writes back on change; the decisions it surfaces (login-item
// status, update availability) are computed by the covered core.

import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppViewModel

    @State private var allowDisplaySleep = false
    @State private var clamshellAC = false
    @State private var preventDiskIdle = false
    @State private var autoOffEnabled = true
    @State private var lowBatteryThreshold = 20.0
    @State private var notifyOnExpiry = true
    @State private var restoreLastSession = false
    @State private var autoCheckUpdates = true
    @State private var autoInstallUpdates = false
    @State private var globalHotkeyEnabled = true
    @State private var triggerOnExternalDisplay = false
    @State private var triggerAppsText = ""
    @State private var presetMinutesList: [Int] = []
    @State private var newPresetMinutes = ""

    var body: some View {
        Form {
            Section("General") {
                Toggle("Launch at login", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                Picker("Appearance", selection: Binding(get: { model.appearance }, set: { model.setAppearance($0) })) {
                    Text("Follow System").tag(Appearance.system)
                    Text("Light").tag(Appearance.light)
                    Text("Dark").tag(Appearance.dark)
                }
                Toggle(isOn: $globalHotkeyEnabled) {
                    LabeledContent("Global toggle hotkey", value: model.hotkeyDisplay)
                }
                .onChange(of: globalHotkeyEnabled) {
                    model.settings.globalHotkeyEnabled = globalHotkeyEnabled
                    model.updateHotkeyRegistration()
                }
            }

            Section("Staying awake") {
                Toggle("Allow the display to sleep (keep only the system awake)", isOn: $allowDisplaySleep)
                    .onChange(of: allowDisplaySleep) {
                        model.settings.allowDisplaySleep = allowDisplaySleep
                        model.assertionFlagsChanged()
                    }
                Toggle("Keep awake with the lid closed", isOn: $clamshellAC)
                    .onChange(of: clamshellAC) {
                        model.settings.clamshellAC = clamshellAC
                        model.assertionFlagsChanged()
                    }
                Text("Lid-closed only works on AC power — macOS sleeps a closed lid on battery regardless.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Changes apply to a running session immediately, without losing the countdown.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Also keep disks from sleeping (advanced)", isOn: $preventDiskIdle)
                    .onChange(of: preventDiskIdle) {
                        model.settings.preventDiskIdle = preventDiskIdle
                        model.assertionFlagsChanged()
                    }
            }

            Section("Quick durations") {
                Text("Shown as pills in the menu. Tap a duration to remove it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !presetMinutesList.isEmpty {
                    CenteredFlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(presetMinutesList, id: \.self) { minutes in
                            Button {
                                updatePresets(presetMinutesList.filter { $0 != minutes })
                            } label: {
                                HStack(spacing: 4) {
                                    Text(DurationFormatter.pillLabel(minutes: minutes)).monospacedDigit()
                                    Image(systemName: "xmark.circle.fill").font(.caption2)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.primary.opacity(0.08), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove \(DurationFormatter.spokenMinutes(minutes))")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                HStack {
                    TextField("Minutes", text: $newPresetMinutes)
                        .frame(width: 90)
                        .onSubmit(addPreset)
                    Button("Add", action: addPreset)
                        .disabled(Int(newPresetMinutes) == nil)
                    Spacer()
                    Button("Reset to defaults") { updatePresets(Settings.defaultPresetMinutes) }
                        .foregroundStyle(.secondary)
                }
            }

            Section("Automatic triggers") {
                Toggle("Keep awake while an external display is connected", isOn: $triggerOnExternalDisplay)
                    .onChange(of: triggerOnExternalDisplay) { model.settings.triggerOnExternalDisplay = triggerOnExternalDisplay }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Keep awake while these apps run")
                    TextField("Bundle IDs, comma-separated", text: $triggerAppsText, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: triggerAppsText) {
                            model.settings.triggerApps =
                                triggerAppsText
                                .split(separator: ",")
                                .map { $0.trimmingCharacters(in: .whitespaces) }
                                .filter { !$0.isEmpty }
                        }
                    Text("e.g. com.apple.FinalCut, us.zoom.xos")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Battery") {
                Toggle("Turn off automatically on low battery", isOn: $autoOffEnabled)
                    .onChange(of: autoOffEnabled) { model.settings.autoOffEnabled = autoOffEnabled }
                if autoOffEnabled {
                    HStack {
                        Text("Threshold")
                        Slider(value: $lowBatteryThreshold, in: 5...50, step: 5)
                            .onChange(of: lowBatteryThreshold) { model.settings.lowBatteryThreshold = Int(lowBatteryThreshold) }
                        Text("\(Int(lowBatteryThreshold))%").monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
            }

            Section("Notifications & sessions") {
                Toggle("Notify when a session ends", isOn: $notifyOnExpiry)
                    .onChange(of: notifyOnExpiry) { model.settings.notifyOnExpiry = notifyOnExpiry }
                Toggle("Restore the last session at launch", isOn: $restoreLastSession)
                    .onChange(of: restoreLastSession) { model.settings.restoreLastSession = restoreLastSession }
            }

            Section("Updates") {
                Toggle("Check for updates automatically", isOn: $autoCheckUpdates)
                    .onChange(of: autoCheckUpdates) { model.settings.autoCheckUpdates = autoCheckUpdates }
                Toggle("Download and install updates automatically", isOn: $autoInstallUpdates)
                    .onChange(of: autoInstallUpdates) { model.settings.autoInstallUpdates = autoInstallUpdates }
                HStack {
                    Button("Check Now") { model.checkForUpdates() }
                        .disabled(model.updateState == .checking || model.updateState == .installing)
                    Spacer()
                    updateStatus
                }
                if case .available = model.updateState {
                    Button {
                        model.installLatestUpdate()
                    } label: {
                        Label("Update & Relaunch", systemImage: "arrow.down.circle.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 520)
        .onAppear(perform: loadFromSettings)
    }

    private func addPreset() {
        guard let minutes = Int(newPresetMinutes) else { return }
        updatePresets(presetMinutesList + [minutes])
        newPresetMinutes = ""
    }

    private func updatePresets(_ values: [Int]) {
        model.setPresetMinutes(values)
        presetMinutesList = model.presetMinutes
    }

    @ViewBuilder private var updateStatus: some View {
        switch model.updateState {
        case .idle:
            EmptyView()
        case .checking:
            Text("Checking…").font(.caption).foregroundStyle(.secondary)
        case .upToDate:
            Text("Up to date").font(.caption).foregroundStyle(.secondary)
        case .available(let version, _):
            Text("Version \(version) available").font(.caption).foregroundStyle(.secondary)
        case .installing:
            Text("Downloading…").font(.caption).foregroundStyle(.secondary)
        case .failed(let message):
            Text(message).font(.caption).foregroundStyle(.red)
        }
    }

    private func loadFromSettings() {
        allowDisplaySleep = model.settings.allowDisplaySleep
        clamshellAC = model.settings.clamshellAC
        preventDiskIdle = model.settings.preventDiskIdle
        autoOffEnabled = model.settings.autoOffEnabled
        lowBatteryThreshold = Double(model.settings.lowBatteryThreshold)
        notifyOnExpiry = model.settings.notifyOnExpiry
        restoreLastSession = model.settings.restoreLastSession
        autoCheckUpdates = model.settings.autoCheckUpdates
        autoInstallUpdates = model.settings.autoInstallUpdates
        globalHotkeyEnabled = model.settings.globalHotkeyEnabled
        triggerOnExternalDisplay = model.settings.triggerOnExternalDisplay
        triggerAppsText = model.settings.triggerApps.joined(separator: ", ")
        presetMinutesList = model.presetMinutes
    }
}
