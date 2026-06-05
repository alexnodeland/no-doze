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
}
