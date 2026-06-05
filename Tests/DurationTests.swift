import XCTest

@testable import NoDozeCore

final class DurationTests: XCTestCase {

    func testClampRejectsZeroAndNegative() {
        XCTAssertNil(Duration.clamp(0))
        XCTAssertNil(Duration.clamp(-5))
    }

    func testClampPassesPositive() {
        XCTAssertEqual(Duration.clamp(600), 600)
    }

    func testClampCapsAtMax() {
        XCTAssertEqual(Duration.clamp(Duration.maxSeconds + 1), Duration.maxSeconds)
    }

    func testCapClampsNegativeToZero() {
        XCTAssertEqual(Duration.cap(-1), 0)
    }

    func testCapPassesAndCaps() {
        XCTAssertEqual(Duration.cap(100), 100)
        XCTAssertEqual(Duration.cap(Duration.maxSeconds + 10), Duration.maxSeconds)
    }

    func testAddIsOverflowSafe() {
        XCTAssertEqual(Duration.add(10, 20), 30)
        XCTAssertEqual(Duration.add(Int.max, 1), Duration.maxSeconds)
        XCTAssertEqual(Duration.add(Duration.maxSeconds, Duration.maxSeconds), Duration.maxSeconds)
    }

    func testMinutesToSeconds() {
        XCTAssertEqual(Duration.minutesToSeconds(30), 1800)
        XCTAssertNil(Duration.minutesToSeconds(0))
        XCTAssertNil(Duration.minutesToSeconds(-5))
        XCTAssertNil(Duration.minutesToSeconds(Int.max))
        XCTAssertEqual(Duration.minutesToSeconds(100_000), Duration.maxSeconds)
    }
}
