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

    // MARK: - Building a snapshot from raw IOKit fields

    private let ac = "AC Power"

    func testSnapshotComputesPercentage() {
        let snapshot = BatterySnapshot.fromPowerSource(capacity: 42, maximum: 100, powerSourceState: "Battery Power", acValue: ac)
        XCTAssertTrue(snapshot.isPresent)
        XCTAssertFalse(snapshot.isCharging)
        XCTAssertEqual(snapshot.percent, 42)
    }

    func testSnapshotScalesAgainstANonHundredMaximum() {
        let snapshot = BatterySnapshot.fromPowerSource(capacity: 25, maximum: 50, powerSourceState: "Battery Power", acValue: ac)
        XCTAssertEqual(snapshot.percent, 50)
    }

    func testSnapshotReadsACAsCharging() {
        let snapshot = BatterySnapshot.fromPowerSource(capacity: 10, maximum: 100, powerSourceState: ac, acValue: ac)
        XCTAssertTrue(snapshot.isCharging)
    }

    /// A zero or missing maximum must not divide by zero.
    func testSnapshotSurvivesAZeroMaximum() {
        let zero = BatterySnapshot.fromPowerSource(capacity: 10, maximum: 0, powerSourceState: ac, acValue: ac)
        XCTAssertEqual(zero.percent, 0)
        XCTAssertTrue(zero.isPresent)
        XCTAssertTrue(zero.isCharging)

        let negative = BatterySnapshot.fromPowerSource(capacity: 10, maximum: -5, powerSourceState: nil, acValue: ac)
        XCTAssertEqual(negative.percent, 0)
    }

    func testSnapshotDefaultsMissingFields() {
        let snapshot = BatterySnapshot.fromPowerSource(capacity: nil, maximum: nil, powerSourceState: nil, acValue: ac)
        XCTAssertTrue(snapshot.isPresent)
        XCTAssertFalse(snapshot.isCharging)
        XCTAssertEqual(snapshot.percent, 0)
    }

    /// Real batteries report over 100% while charging; the threshold comparison
    /// should never see a value outside 0...100.
    func testSnapshotClampsToAHundred() {
        let over = BatterySnapshot.fromPowerSource(capacity: 120, maximum: 100, powerSourceState: ac, acValue: ac)
        XCTAssertEqual(over.percent, 100)

        let under = BatterySnapshot.fromPowerSource(capacity: -20, maximum: 100, powerSourceState: nil, acValue: ac)
        XCTAssertEqual(under.percent, 0)
    }

    func testAbsentSnapshotNeverTriggersAutoOff() {
        XCTAssertFalse(BatteryPolicy.shouldAutoOff(.absent, lowThreshold: 20))
        XCTAssertTrue(BatteryPolicy.shouldRearm(.absent, lowThreshold: 20, margin: 5))
    }
}
