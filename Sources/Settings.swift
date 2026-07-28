// Settings.swift
// The settings model over the KeyValueStore port, with versioned migration.
// In coverage. Imports only Foundation.

import Foundation

/// The popover/settings appearance override (ADR 0010 / appearance feature).
enum Appearance: String, Equatable, CaseIterable {
    case system
    case light
    case dark
}

final class Settings {
    private let store: KeyValueStore
    static let currentVersion = 1
    static let defaultLowBatteryThreshold = 20
    static let lowBatteryMargin = 5

    init(store: KeyValueStore) {
        self.store = store
        migrate()
    }

    private enum Key {
        static let version = "settingsVersion"
        static let appearance = "appearance"
        static let allowDisplaySleep = "allowDisplaySleep"
        static let clamshellAC = "clamshellAC"
        static let preventDiskIdle = "preventDiskIdle"
        static let lowBatteryThreshold = "lowBatteryThreshold"
        static let autoOffEnabled = "lowBatteryAutoOff"
        static let notifyOnExpiry = "notifyOnExpiry"
        static let restoreLastSession = "restoreLastSession"
        static let autoCheckUpdates = "autoCheckUpdates"
        static let globalHotkeyEnabled = "globalHotkeyEnabled"
        static let triggerOnExternalDisplay = "triggerOnExternalDisplay"
        static let triggerApps = "triggerApps"
        static let lastSession = "lastSession"
        static let autoInstallUpdates = "autoInstallUpdates"
        static let lastUpdateCheck = "lastUpdateCheck"
        static let presetMinutes = "presetMinutes"
    }

    static let defaultPresetMinutes = [5, 10, 15, 30, 60, 120, 240]

    /// Drop non-positive values, de-duplicate, and sort ascending.
    static func normalizePresetMinutes(_ values: [Int]) -> [Int] {
        Array(Set(values.filter { $0 > 0 })).sorted()
    }

    var appearance: Appearance {
        get { Appearance(rawValue: store.string(forKey: Key.appearance) ?? "") ?? .system }
        set { store.set(newValue.rawValue, forKey: Key.appearance) }
    }

    var allowDisplaySleep: Bool {
        get { store.bool(forKey: Key.allowDisplaySleep) ?? false }
        set { store.set(newValue, forKey: Key.allowDisplaySleep) }
    }

    var clamshellAC: Bool {
        get { store.bool(forKey: Key.clamshellAC) ?? false }
        set { store.set(newValue, forKey: Key.clamshellAC) }
    }

    var preventDiskIdle: Bool {
        get { store.bool(forKey: Key.preventDiskIdle) ?? false }
        set { store.set(newValue, forKey: Key.preventDiskIdle) }
    }

    var lowBatteryThreshold: Int {
        get { store.integer(forKey: Key.lowBatteryThreshold) ?? Settings.defaultLowBatteryThreshold }
        set { store.set(newValue, forKey: Key.lowBatteryThreshold) }
    }

    var autoOffEnabled: Bool {
        get { store.bool(forKey: Key.autoOffEnabled) ?? true }
        set { store.set(newValue, forKey: Key.autoOffEnabled) }
    }

    var notifyOnExpiry: Bool {
        get { store.bool(forKey: Key.notifyOnExpiry) ?? true }
        set { store.set(newValue, forKey: Key.notifyOnExpiry) }
    }

    var restoreLastSession: Bool {
        get { store.bool(forKey: Key.restoreLastSession) ?? false }
        set { store.set(newValue, forKey: Key.restoreLastSession) }
    }

    var autoCheckUpdates: Bool {
        get { store.bool(forKey: Key.autoCheckUpdates) ?? true }
        set { store.set(newValue, forKey: Key.autoCheckUpdates) }
    }

    var autoInstallUpdates: Bool {
        get { store.bool(forKey: Key.autoInstallUpdates) ?? false }
        set { store.set(newValue, forKey: Key.autoInstallUpdates) }
    }

    /// The timestamp of the last update check (nil if never checked).
    var lastUpdateCheck: Date? {
        get {
            let epoch = store.integer(forKey: Key.lastUpdateCheck) ?? 0
            return epoch == 0 ? nil : Date(timeIntervalSince1970: TimeInterval(epoch))
        }
        set { store.set(newValue.map { Int($0.timeIntervalSince1970) } ?? 0, forKey: Key.lastUpdateCheck) }
    }

    var globalHotkeyEnabled: Bool {
        get { store.bool(forKey: Key.globalHotkeyEnabled) ?? true }
        set { store.set(newValue, forKey: Key.globalHotkeyEnabled) }
    }

    var triggerOnExternalDisplay: Bool {
        get { store.bool(forKey: Key.triggerOnExternalDisplay) ?? false }
        set { store.set(newValue, forKey: Key.triggerOnExternalDisplay) }
    }

    /// Bundle identifiers whose running state keeps the Mac awake (stored comma-joined).
    var triggerApps: [String] {
        get {
            let raw = store.string(forKey: Key.triggerApps) ?? ""
            if raw.isEmpty {
                return []
            }
            return raw.split(separator: ",").map(String.init)
        }
        set { store.set(newValue.joined(separator: ","), forKey: Key.triggerApps) }
    }

    /// User-configurable quick-duration presets, in minutes (shown as menu pills).
    /// Absent → the defaults; explicitly emptied → `[]`.
    ///
    /// The getter normalizes as well as the setter: the store is writable from
    /// outside the app (`defaults write`, a preferences sync, an older build), and
    /// the views key their `ForEach` on the minutes value — a duplicate would be a
    /// duplicate SwiftUI identity.
    var presetMinutes: [Int] {
        get {
            guard let raw = store.string(forKey: Key.presetMinutes) else {
                return Settings.defaultPresetMinutes
            }
            return Settings.normalizePresetMinutes(raw.split(separator: ",").compactMap { Int($0) })
        }
        set {
            let normalized = Settings.normalizePresetMinutes(newValue)
            store.set(normalized.map(String.init).joined(separator: ","), forKey: Key.presetMinutes)
        }
    }

    /// The most recent session, for restore-on-launch.
    var lastSession: AwakeMode? {
        get { Settings.decodeMode(store.string(forKey: Key.lastSession)) }
        set { store.set(Settings.encodeMode(newValue), forKey: Key.lastSession) }
    }

    /// The caffeinate assertion flags implied by the current settings.
    var assertionFlags: AssertionFlags {
        AssertionFlags(preventDisplaySleep: !allowDisplaySleep, preventDiskIdle: preventDiskIdle, clamshellAC: clamshellAC)
    }

    static func encodeMode(_ mode: AwakeMode?) -> String {
        switch mode {
        case .none: return ""
        case .indefinite: return "indefinite"
        case .timed(let seconds): return "timed:\(seconds)"
        }
    }

    static func decodeMode(_ raw: String?) -> AwakeMode? {
        guard let raw, !raw.isEmpty else {
            return nil
        }
        if raw == "indefinite" {
            return .indefinite
        }
        let parts = raw.split(separator: ":")
        guard parts.count == 2, parts[0] == "timed", let seconds = Int(parts[1]) else {
            return nil
        }
        return .timed(seconds: seconds)
    }

    private func migrate() {
        let stored = store.integer(forKey: Key.version) ?? 0
        guard stored < Settings.currentVersion else {
            return
        }
        store.set(Settings.currentVersion, forKey: Key.version)
    }
}
