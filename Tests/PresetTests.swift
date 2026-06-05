import XCTest

@testable import NoDozeCore

final class PresetTests: XCTestCase {

    func testPresetSeconds() {
        XCTAssertEqual(Preset.fiveMinutes.seconds, 300)
        XCTAssertEqual(Preset.tenMinutes.seconds, 600)
        XCTAssertEqual(Preset.fifteenMinutes.seconds, 900)
        XCTAssertEqual(Preset.thirtyMinutes.seconds, 1800)
        XCTAssertEqual(Preset.oneHour.seconds, 3600)
        XCTAssertEqual(Preset.twoHours.seconds, 7200)
        XCTAssertEqual(Preset.fourHours.seconds, 14400)
        XCTAssertNil(Preset.indefinite.seconds)
    }

    func testEveryPresetHasANonEmptyLabel() {
        for preset in Preset.allCases {
            XCTAssertFalse(preset.label.isEmpty)
        }
    }

    func testSpecificLabels() {
        XCTAssertEqual(Preset.fiveMinutes.label, "5 minutes")
        XCTAssertEqual(Preset.oneHour.label, "1 hour")
        XCTAssertEqual(Preset.indefinite.label, "Indefinitely")
    }

    func testMode() {
        XCTAssertEqual(Preset.thirtyMinutes.mode, .timed(seconds: 1800))
        XCTAssertEqual(Preset.indefinite.mode, .indefinite)
    }

    func testTimedPresetsExcludeIndefinite() {
        XCTAssertEqual(Preset.timedPresets.count, 7)
        XCTAssertFalse(Preset.timedPresets.contains(.indefinite))
    }

    func testCustomMinutes() {
        XCTAssertEqual(Preset.customMinutes(30), 1800)
        XCTAssertNil(Preset.customMinutes(0))
        XCTAssertNil(Preset.customMinutes(-1))
    }

    func testCaseIterableCount() {
        XCTAssertEqual(Preset.allCases.count, 8)
    }
}
