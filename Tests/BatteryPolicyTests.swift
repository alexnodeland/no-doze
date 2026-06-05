import XCTest

@testable import NoDozeCore

final class BatteryPolicyTests: XCTestCase {

    private func battery(_ percent: Int, charging: Bool = false, present: Bool = true) -> BatterySnapshot {
        BatterySnapshot(isPresent: present, isCharging: charging, percent: percent)
    }

    func testAutoOffBelowThreshold() {
        XCTAssertTrue(BatteryPolicy.shouldAutoOff(battery(19), lowThreshold: 20))
    }

    func testAutoOffAtBoundary() {
        XCTAssertTrue(BatteryPolicy.shouldAutoOff(battery(20), lowThreshold: 20))
    }

    func testNoAutoOffAboveThreshold() {
        XCTAssertFalse(BatteryPolicy.shouldAutoOff(battery(25), lowThreshold: 20))
    }

    func testNoAutoOffWhenCharging() {
        XCTAssertFalse(BatteryPolicy.shouldAutoOff(battery(15, charging: true), lowThreshold: 20))
    }

    func testNoAutoOffWhenNoBattery() {
        XCTAssertFalse(BatteryPolicy.shouldAutoOff(battery(0, present: false), lowThreshold: 20))
    }

    func testRearmWhenNoBattery() {
        XCTAssertTrue(BatteryPolicy.shouldRearm(battery(0, present: false), lowThreshold: 20, margin: 5))
    }

    func testRearmWhenCharging() {
        XCTAssertTrue(BatteryPolicy.shouldRearm(battery(10, charging: true), lowThreshold: 20, margin: 5))
    }

    func testNoRearmWithinMargin() {
        XCTAssertFalse(BatteryPolicy.shouldRearm(battery(21), lowThreshold: 20, margin: 5))
    }

    func testRearmAboveMargin() {
        XCTAssertTrue(BatteryPolicy.shouldRearm(battery(26), lowThreshold: 20, margin: 5))
    }
}
