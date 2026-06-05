import XCTest

@testable import NoDozeCore

final class AwakeStateTests: XCTestCase {

    func testMonoInstantAdding() {
        let base = MonoInstant(nanos: 1_000_000_000)
        XCTAssertEqual(base.adding(seconds: 60), MonoInstant(nanos: 61_000_000_000))
    }

    func testMonoInstantAddingNegativeIsClampedToZero() {
        let base = MonoInstant(nanos: 5_000_000_000)
        XCTAssertEqual(base.adding(seconds: -10), base)
    }

    func testSecondsRemainingPositive() {
        let now = MonoInstant(nanos: 1_000_000_000)
        let deadline = MonoInstant(nanos: 301_000_000_000)
        XCTAssertEqual(deadline.secondsRemaining(since: now), 300)
    }

    func testSecondsRemainingClampsAtZeroWhenPassed() {
        let now = MonoInstant(nanos: 500_000_000_000)
        let deadline = MonoInstant(nanos: 100_000_000_000)
        XCTAssertEqual(deadline.secondsRemaining(since: now), 0)
    }

    func testEpoch() {
        XCTAssertNil(AwakeState.idle.epoch)
        XCTAssertEqual(AwakeState.awakeIndefinite(epoch: 5).epoch, 5)
        let until = AwakeState.awakeUntil(deadline: MonoInstant(nanos: 0), displayDeadline: Date(timeIntervalSince1970: 0), epoch: 7)
        XCTAssertEqual(until.epoch, 7)
    }

    func testIsActive() {
        XCTAssertFalse(AwakeState.idle.isActive)
        XCTAssertTrue(AwakeState.awakeIndefinite(epoch: 1).isActive)
        let until = AwakeState.awakeUntil(deadline: MonoInstant(nanos: 0), displayDeadline: Date(timeIntervalSince1970: 0), epoch: 1)
        XCTAssertTrue(until.isActive)
    }
}
