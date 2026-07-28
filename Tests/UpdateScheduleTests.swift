import XCTest

@testable import NoDozeCore

final class UpdateScheduleTests: XCTestCase {

    private let epoch = Date(timeIntervalSince1970: 1_000_000)

    func testNeverCheckedIsDue() {
        XCTAssertTrue(UpdateSchedule.isCheckDue(lastCheck: nil, now: epoch))
    }

    func testRecentCheckIsNotDue() {
        let lastCheck = epoch
        let now = epoch.addingTimeInterval(3600)  // 1 hour later
        XCTAssertFalse(UpdateSchedule.isCheckDue(lastCheck: lastCheck, now: now))
    }

    func testOldCheckIsDue() {
        let lastCheck = epoch
        let now = epoch.addingTimeInterval(UpdateSchedule.dailyInterval + 1)
        XCTAssertTrue(UpdateSchedule.isCheckDue(lastCheck: lastCheck, now: now))
    }

    func testExactlyIntervalIsDue() {
        let lastCheck = epoch
        let now = epoch.addingTimeInterval(UpdateSchedule.dailyInterval)
        XCTAssertTrue(UpdateSchedule.isCheckDue(lastCheck: lastCheck, now: now))
    }

    // MARK: - Check trigger (cache policy)

    /// GitHub serves the releases endpoint with max-age=60, so a cached answer to a
    /// button press is indistinguishable from a broken button.
    func testAUserInitiatedCheckBypassesTheCache() {
        XCTAssertTrue(UpdateCheckTrigger.user.bypassesCache)
    }

    func testTheDailyPollMayUseTheCache() {
        XCTAssertFalse(UpdateCheckTrigger.automatic.bypassesCache)
    }
}
