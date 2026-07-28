import XCTest

@testable import NoDozeCore

final class DurationFormatterTests: XCTestCase {

    func testClockUnderAnHour() {
        XCTAssertEqual(DurationFormatter.secondsToClock(541), "09:01")
    }

    func testClockOverAnHour() {
        XCTAssertEqual(DurationFormatter.secondsToClock(7325), "2:02:05")
    }

    func testClockZero() {
        XCTAssertEqual(DurationFormatter.secondsToClock(0), "00:00")
    }

    func testClockNegativeClampsToZero() {
        XCTAssertEqual(DurationFormatter.secondsToClock(-5), "00:00")
    }

    func testClockThreeDigitHours() {
        XCTAssertEqual(DurationFormatter.secondsToClock(360_000), "100:00:00")
    }

    func testCoarseUnderAnHour() {
        XCTAssertEqual(DurationFormatter.coarseRemainingLabel(541), "9m")
    }

    func testCoarseExactHour() {
        XCTAssertEqual(DurationFormatter.coarseRemainingLabel(3600), "1h")
    }

    func testCoarseHoursAndMinutes() {
        XCTAssertEqual(DurationFormatter.coarseRemainingLabel(7325), "2h02m")
    }

    func testCoarseNegativeAndZero() {
        XCTAssertEqual(DurationFormatter.coarseRemainingLabel(-5), "0m")
        XCTAssertEqual(DurationFormatter.coarseRemainingLabel(0), "0m")
    }

    func testPillLabel() {
        XCTAssertEqual(DurationFormatter.pillLabel(minutes: 5), "5m")
        XCTAssertEqual(DurationFormatter.pillLabel(minutes: 45), "45m")
        XCTAssertEqual(DurationFormatter.pillLabel(minutes: 60), "1h")
        XCTAssertEqual(DurationFormatter.pillLabel(minutes: 90), "1h30m")
        XCTAssertEqual(DurationFormatter.pillLabel(minutes: 105), "1h45m")
        XCTAssertEqual(DurationFormatter.pillLabel(minutes: 240), "4h")
        XCTAssertEqual(DurationFormatter.pillLabel(minutes: 0), "0m")
        XCTAssertEqual(DurationFormatter.pillLabel(minutes: -5), "0m")
    }

    // MARK: - Spoken forms (accessibility labels)

    func testSpokenMinutesSingularAndPlural() {
        XCTAssertEqual(DurationFormatter.spokenMinutes(1), "1 minute")
        XCTAssertEqual(DurationFormatter.spokenMinutes(45), "45 minutes")
        XCTAssertEqual(DurationFormatter.spokenMinutes(60), "1 hour")
        XCTAssertEqual(DurationFormatter.spokenMinutes(120), "2 hours")
        XCTAssertEqual(DurationFormatter.spokenMinutes(61), "1 hour 1 minute")
        XCTAssertEqual(DurationFormatter.spokenMinutes(105), "1 hour 45 minutes")
        XCTAssertEqual(DurationFormatter.spokenMinutes(150), "2 hours 30 minutes")
    }

    func testSpokenMinutesZeroAndNegative() {
        XCTAssertEqual(DurationFormatter.spokenMinutes(0), "0 minutes")
        XCTAssertEqual(DurationFormatter.spokenMinutes(-5), "0 minutes")
    }

    func testSpokenRemainingRoundsUpToTheNextMinute() {
        XCTAssertEqual(DurationFormatter.spokenRemaining(1), "1 minute")
        XCTAssertEqual(DurationFormatter.spokenRemaining(59), "1 minute")
        XCTAssertEqual(DurationFormatter.spokenRemaining(60), "1 minute")
        XCTAssertEqual(DurationFormatter.spokenRemaining(61), "2 minutes")
        XCTAssertEqual(DurationFormatter.spokenRemaining(3600), "1 hour")
    }

    func testSpokenRemainingZeroAndNegative() {
        XCTAssertEqual(DurationFormatter.spokenRemaining(0), "0 minutes")
        XCTAssertEqual(DurationFormatter.spokenRemaining(-30), "0 minutes")
    }
}
