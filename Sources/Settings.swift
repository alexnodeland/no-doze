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
        static let lowBatteryThreshold = "lowBatteryThreshold"
        static let autoOffEnabled = "lowBatteryAutoOff"
        static let notifyOnExpiry = "notifyOnExpiry"
        static let restoreLastSession = "restoreLastSession"
        static let autoCheckUpdates = "autoCheckUpdates"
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

    /// The caffeinate assertion flags implied by the current settings.
    var assertionFlags: AssertionFlags {
        AssertionFlags(preventDisplaySleep: !allowDisplaySleep, clamshellAC: clamshellAC)
    }

    private func migrate() {
        let stored = store.integer(forKey: Key.version) ?? 0
        guard stored < Settings.currentVersion else {
            return
        }
        store.set(Settings.currentVersion, forKey: Key.version)
    }
}
