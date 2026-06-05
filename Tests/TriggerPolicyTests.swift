import XCTest

@testable import NoDozeCore

final class TriggerPolicyTests: XCTestCase {

    private func conditions(
        watched: Set<String> = [],
        running: Set<String> = [],
        displayTrigger: Bool = false,
        displayConnected: Bool = false
    ) -> TriggerConditions {
        TriggerConditions(
            watchedApps: watched,
            runningApps: running,
            triggerOnExternalDisplay: displayTrigger,
            externalDisplayConnected: displayConnected
        )
    }

    func testWatchedAppRunningHoldsAwake() {
        XCTAssertTrue(TriggerPolicy.shouldHoldAwake(conditions(watched: ["A"], running: ["A", "B"])))
    }

    func testExternalDisplayHoldsAwakeWhenEnabledAndConnected() {
        XCTAssertTrue(
            TriggerPolicy.shouldHoldAwake(conditions(watched: ["A"], running: ["B"], displayTrigger: true, displayConnected: true))
        )
    }

    func testExternalDisplayEnabledButNotConnected() {
        XCTAssertFalse(
            TriggerPolicy.shouldHoldAwake(conditions(watched: ["A"], running: ["B"], displayTrigger: true, displayConnected: false))
        )
    }

    func testExternalDisplayConnectedButTriggerDisabled() {
        XCTAssertFalse(
            TriggerPolicy.shouldHoldAwake(conditions(watched: ["A"], running: ["B"], displayTrigger: false, displayConnected: true))
        )
    }

    func testNoTriggersMeansNoHold() {
        XCTAssertFalse(TriggerPolicy.shouldHoldAwake(conditions()))
    }
}
