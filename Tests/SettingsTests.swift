import XCTest

@testable import NoDozeCore

final class SettingsTests: XCTestCase {

    func testDefaults() {
        let settings = Settings(store: FakeKeyValueStore())
        XCTAssertEqual(settings.appearance, .system)
        XCTAssertFalse(settings.allowDisplaySleep)
        XCTAssertFalse(settings.clamshellAC)
        XCTAssertEqual(settings.lowBatteryThreshold, 20)
        XCTAssertTrue(settings.autoOffEnabled)
        XCTAssertTrue(settings.notifyOnExpiry)
        XCTAssertFalse(settings.restoreLastSession)
        XCTAssertTrue(settings.autoCheckUpdates)
    }

    func testAppearanceRoundTrips() {
        let settings = Settings(store: FakeKeyValueStore())
        settings.appearance = .dark
        XCTAssertEqual(settings.appearance, .dark)
        settings.appearance = .light
        XCTAssertEqual(settings.appearance, .light)
    }

    func testInvalidAppearanceStringFallsBackToSystem() {
        let store = FakeKeyValueStore()
        store.set("garbage", forKey: "appearance")
        XCTAssertEqual(Settings(store: store).appearance, .system)
    }

    func testBooleanAndIntSettersRoundTrip() {
        let settings = Settings(store: FakeKeyValueStore())
        settings.allowDisplaySleep = true
        settings.clamshellAC = true
        settings.lowBatteryThreshold = 30
        settings.autoOffEnabled = false
        settings.notifyOnExpiry = false
        settings.restoreLastSession = true
        settings.autoCheckUpdates = false
        XCTAssertTrue(settings.allowDisplaySleep)
        XCTAssertTrue(settings.clamshellAC)
        XCTAssertEqual(settings.lowBatteryThreshold, 30)
        XCTAssertFalse(settings.autoOffEnabled)
        XCTAssertFalse(settings.notifyOnExpiry)
        XCTAssertTrue(settings.restoreLastSession)
        XCTAssertFalse(settings.autoCheckUpdates)
    }

    func testAssertionFlagsDefault() {
        let settings = Settings(store: FakeKeyValueStore())
        XCTAssertEqual(settings.assertionFlags, .fullyAwake)
    }

    func testAssertionFlagsWithDisplaySleepAndClamshell() {
        let settings = Settings(store: FakeKeyValueStore())
        settings.allowDisplaySleep = true
        settings.clamshellAC = true
        XCTAssertEqual(settings.assertionFlags, AssertionFlags(preventDisplaySleep: false, clamshellAC: true))
    }

    func testMigrationStampsVersionOnFreshStore() {
        let store = FakeKeyValueStore()
        _ = Settings(store: store)
        XCTAssertEqual(store.integer(forKey: "settingsVersion"), Settings.currentVersion)
    }

    func testMigrationIsANoOpWhenCurrent() {
        let store = FakeKeyValueStore()
        store.set(Settings.currentVersion, forKey: "settingsVersion")
        _ = Settings(store: store)
        XCTAssertEqual(store.integer(forKey: "settingsVersion"), Settings.currentVersion)
    }

    // MARK: - v0.2 additions

    func testNewDefaults() {
        let settings = Settings(store: FakeKeyValueStore())
        XCTAssertFalse(settings.preventDiskIdle)
        XCTAssertTrue(settings.globalHotkeyEnabled)
        XCTAssertFalse(settings.triggerOnExternalDisplay)
        XCTAssertEqual(settings.triggerApps, [])
        XCTAssertNil(settings.lastSession)
    }

    func testNewSettersRoundTrip() {
        let settings = Settings(store: FakeKeyValueStore())
        settings.preventDiskIdle = true
        settings.globalHotkeyEnabled = false
        settings.triggerOnExternalDisplay = true
        XCTAssertTrue(settings.preventDiskIdle)
        XCTAssertFalse(settings.globalHotkeyEnabled)
        XCTAssertTrue(settings.triggerOnExternalDisplay)
    }

    func testTriggerAppsRoundTrip() {
        let settings = Settings(store: FakeKeyValueStore())
        settings.triggerApps = ["com.apple.FinalCut", "com.zoom.xos"]
        XCTAssertEqual(settings.triggerApps, ["com.apple.FinalCut", "com.zoom.xos"])
        settings.triggerApps = []
        XCTAssertEqual(settings.triggerApps, [])
    }

    func testLastSessionRoundTrip() {
        let settings = Settings(store: FakeKeyValueStore())
        settings.lastSession = .indefinite
        XCTAssertEqual(settings.lastSession, .indefinite)
        settings.lastSession = .timed(seconds: 1800)
        XCTAssertEqual(settings.lastSession, .timed(seconds: 1800))
        settings.lastSession = nil
        XCTAssertNil(settings.lastSession)
    }

    func testAssertionFlagsWithDiskIdle() {
        let settings = Settings(store: FakeKeyValueStore())
        settings.preventDiskIdle = true
        XCTAssertTrue(settings.assertionFlags.preventDiskIdle)
    }

    func testEncodeMode() {
        XCTAssertEqual(Settings.encodeMode(nil), "")
        XCTAssertEqual(Settings.encodeMode(.indefinite), "indefinite")
        XCTAssertEqual(Settings.encodeMode(.timed(seconds: 600)), "timed:600")
    }

    func testDecodeMode() {
        XCTAssertNil(Settings.decodeMode(nil))
        XCTAssertNil(Settings.decodeMode(""))
        XCTAssertEqual(Settings.decodeMode("indefinite"), .indefinite)
        XCTAssertEqual(Settings.decodeMode("timed:1800"), .timed(seconds: 1800))
        XCTAssertNil(Settings.decodeMode("garbage"))
        XCTAssertNil(Settings.decodeMode("foo:1"))
        XCTAssertNil(Settings.decodeMode("timed:abc"))
        XCTAssertNil(Settings.decodeMode("timed:1:2"))
    }

    // MARK: - v0.3 update settings

    func testUpdateDefaults() {
        let settings = Settings(store: FakeKeyValueStore())
        XCTAssertFalse(settings.autoInstallUpdates)
        XCTAssertNil(settings.lastUpdateCheck)
    }

    func testAutoInstallRoundTrip() {
        let settings = Settings(store: FakeKeyValueStore())
        settings.autoInstallUpdates = true
        XCTAssertTrue(settings.autoInstallUpdates)
    }

    func testLastUpdateCheckRoundTrip() {
        let settings = Settings(store: FakeKeyValueStore())
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        settings.lastUpdateCheck = date
        XCTAssertEqual(settings.lastUpdateCheck?.timeIntervalSince1970, 1_700_000_000)
        settings.lastUpdateCheck = nil
        XCTAssertNil(settings.lastUpdateCheck)
    }

    // MARK: - Configurable preset minutes

    func testPresetMinutesDefaultsWhenUnset() {
        let settings = Settings(store: FakeKeyValueStore())
        XCTAssertEqual(settings.presetMinutes, [5, 10, 15, 30, 60, 120, 240])
    }

    func testPresetMinutesRoundTripNormalizes() {
        let settings = Settings(store: FakeKeyValueStore())
        settings.presetMinutes = [30, 5, 5, 105, 60]  // unsorted + duplicate
        XCTAssertEqual(settings.presetMinutes, [5, 30, 60, 105])
    }

    func testPresetMinutesCanBeEmptied() {
        let settings = Settings(store: FakeKeyValueStore())
        settings.presetMinutes = []
        XCTAssertEqual(settings.presetMinutes, [])
    }

    func testPresetMinutesDropsInvalidStoredValues() {
        let store = FakeKeyValueStore()
        store.set("5,abc,-3,30", forKey: "presetMinutes")
        XCTAssertEqual(Settings(store: store).presetMinutes, [5, 30])
    }

    func testPresetMinutesGetterNormalizesAForeignWrite() {
        // The store is writable from outside the app (`defaults write`, an older
        // build, a preferences sync), and the views key their ForEach on the value.
        let store = FakeKeyValueStore()
        store.set("60,5,5,30,60", forKey: "presetMinutes")
        XCTAssertEqual(Settings(store: store).presetMinutes, [5, 30, 60])
    }

    func testNormalizePresetMinutes() {
        XCTAssertEqual(Settings.normalizePresetMinutes([60, 5, 5, -1, 0, 30]), [5, 30, 60])
        XCTAssertEqual(Settings.normalizePresetMinutes([]), [])
    }
}
