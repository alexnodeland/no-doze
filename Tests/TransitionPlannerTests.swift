import XCTest

@testable import NoDozeCore

final class TransitionPlannerTests: XCTestCase {

    // MARK: - Helpers

    private func ctx(
        now: Int = 0,
        wall: Int = 0,
        pid: Int32 = 4242,
        flags: AssertionFlags = .fullyAwake,
        armed: Bool = true,
        low: Int = 20
    ) -> PlanContext {
        PlanContext(
            now: MonoInstant(nanos: UInt64(now) * 1_000_000_000),
            wallNow: Date(timeIntervalSince1970: TimeInterval(wall)),
            pid: pid,
            flags: flags,
            batteryArmed: armed,
            batteryLowThreshold: low
        )
    }

    private func plan(_ state: AwakeState, _ event: Event, _ context: PlanContext? = nil) -> Plan {
        TransitionPlanner.plan(state: state, event: event, context: context ?? ctx())
    }

    private func awakeUntil(remaining: Int, epoch: UInt64, now: Int = 0) -> AwakeState {
        .awakeUntil(
            deadline: MonoInstant(nanos: UInt64(now + remaining) * 1_000_000_000),
            displayDeadline: Date(timeIntervalSince1970: 0),
            epoch: epoch
        )
    }

    private func assertAwakeUntil(_ state: AwakeState, epoch: UInt64, file: StaticString = #filePath, line: UInt = #line) {
        guard case .awakeUntil(_, _, let actual) = state else {
            return XCTFail("expected awakeUntil, got \(state)", file: file, line: line)
        }
        XCTAssertEqual(actual, epoch, file: file, line: line)
    }

    private let lowBattery = BatterySnapshot(isPresent: true, isCharging: false, percent: 10)
    private let highBattery = BatterySnapshot(isPresent: true, isCharging: false, percent: 80)

    // MARK: - Activate (indefinite)

    func testActivateIndefiniteFromIdle() {
        let result = plan(.idle, .activate(.indefinite))
        XCTAssertEqual(result.nextState, .awakeIndefinite(epoch: 1))
        XCTAssertEqual(result.effects, [.spawn(argv: ["-d", "-i", "-w", "4242"], epoch: 1)])
    }

    func testActivateIndefiniteReTapIsNoOp() {
        let result = plan(.awakeIndefinite(epoch: 3), .activate(.indefinite))
        XCTAssertEqual(result.nextState, .awakeIndefinite(epoch: 3))
        XCTAssertEqual(result.effects, [])
    }

    func testActivateIndefiniteFromTimedHandsOff() {
        let result = plan(awakeUntil(remaining: 100, epoch: 5), .activate(.indefinite))
        XCTAssertEqual(result.nextState, .awakeIndefinite(epoch: 6))
        XCTAssertEqual(
            result.effects,
            [
                .spawn(argv: ["-d", "-i", "-w", "4242"], epoch: 6),
                .clearTerminationHandler(epoch: 5),
                .stop(epoch: 5),
                .cancelScheduler(epoch: 5),
                .cancelNotification(epoch: 5),
            ]
        )
    }

    // MARK: - Activate (timed)

    func testActivateTimedFromIdle() {
        let result = plan(.idle, .activate(.timed(seconds: 1800)))
        assertAwakeUntil(result.nextState, epoch: 1)
        XCTAssertEqual(
            result.effects,
            [
                .spawn(argv: ["-d", "-i", "-t", "1800", "-w", "4242"], epoch: 1),
                .armScheduler(seconds: 1800, epoch: 1),
                .scheduleNotification(seconds: 1800, epoch: 1),
            ]
        )
    }

    func testActivateTimedZeroIsClampNoOp() {
        let result = plan(.idle, .activate(.timed(seconds: 0)))
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(result.effects, [])
    }

    func testActivateTimedFromIndefiniteHandsOff() {
        let result = plan(.awakeIndefinite(epoch: 2), .activate(.timed(seconds: 1800)))
        assertAwakeUntil(result.nextState, epoch: 3)
        XCTAssertEqual(
            result.effects,
            [
                .spawn(argv: ["-d", "-i", "-t", "1800", "-w", "4242"], epoch: 3),
                .clearTerminationHandler(epoch: 2),
                .stop(epoch: 2),
                .armScheduler(seconds: 1800, epoch: 3),
                .scheduleNotification(seconds: 1800, epoch: 3),
            ]
        )
    }

    func testReactivateTimedFromTimedHandsOff() {
        let result = plan(awakeUntil(remaining: 100, epoch: 4), .activate(.timed(seconds: 600)))
        assertAwakeUntil(result.nextState, epoch: 5)
        XCTAssertEqual(
            result.effects,
            [
                .spawn(argv: ["-d", "-i", "-t", "600", "-w", "4242"], epoch: 5),
                .clearTerminationHandler(epoch: 4),
                .stop(epoch: 4),
                .cancelScheduler(epoch: 4),
                .armScheduler(seconds: 600, epoch: 5),
                .cancelNotification(epoch: 4),
                .scheduleNotification(seconds: 600, epoch: 5),
            ]
        )
    }

    // MARK: - Toggle

    func testToggleFromIdleActivatesIndefinite() {
        let result = plan(.idle, .toggle)
        XCTAssertEqual(result.nextState, .awakeIndefinite(epoch: 1))
        XCTAssertEqual(result.effects, [.spawn(argv: ["-d", "-i", "-w", "4242"], epoch: 1)])
    }

    func testToggleFromIndefiniteDeactivates() {
        let result = plan(.awakeIndefinite(epoch: 2), .toggle)
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(result.effects, [.clearTerminationHandler(epoch: 2), .stop(epoch: 2)])
    }

    func testToggleFromTimedDeactivates() {
        let result = plan(awakeUntil(remaining: 100, epoch: 8), .toggle)
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(
            result.effects,
            [
                .clearTerminationHandler(epoch: 8),
                .cancelScheduler(epoch: 8),
                .stop(epoch: 8),
                .cancelNotification(epoch: 8),
            ]
        )
    }

    // MARK: - Deactivate

    func testDeactivateFromIdleIsNoOp() {
        let result = plan(.idle, .deactivate)
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(result.effects, [])
    }

    func testDeactivateFromIndefinite() {
        let result = plan(.awakeIndefinite(epoch: 2), .deactivate)
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(result.effects, [.clearTerminationHandler(epoch: 2), .stop(epoch: 2)])
    }

    func testDeactivateFromTimed() {
        let result = plan(awakeUntil(remaining: 100, epoch: 3), .deactivate)
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(
            result.effects,
            [
                .clearTerminationHandler(epoch: 3),
                .cancelScheduler(epoch: 3),
                .stop(epoch: 3),
                .cancelNotification(epoch: 3),
            ]
        )
    }

    // MARK: - Extend

    func testExtendFromIdleIsNoOp() {
        let result = plan(.idle, .extend(seconds: 300))
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(result.effects, [])
    }

    func testExtendFromIndefiniteIsNoOpAndEngineUntouched() {
        let result = plan(.awakeIndefinite(epoch: 2), .extend(seconds: 300))
        XCTAssertEqual(result.nextState, .awakeIndefinite(epoch: 2))
        XCTAssertEqual(result.effects, [])
    }

    func testExtendZeroIsClampNoOp() {
        let result = plan(awakeUntil(remaining: 500, epoch: 5), .extend(seconds: 0))
        assertAwakeUntil(result.nextState, epoch: 5)
        XCTAssertEqual(result.effects, [])
    }

    func testExtendFromTimedSpawnsBeforeKill() {
        let result = plan(awakeUntil(remaining: 500, epoch: 5), .extend(seconds: 300))
        assertAwakeUntil(result.nextState, epoch: 6)
        XCTAssertEqual(
            result.effects,
            [
                .spawn(argv: ["-d", "-i", "-t", "800", "-w", "4242"], epoch: 6),
                .clearTerminationHandler(epoch: 5),
                .stop(epoch: 5),
                .cancelScheduler(epoch: 5),
                .armScheduler(seconds: 800, epoch: 6),
                .cancelNotification(epoch: 5),
                .scheduleNotification(seconds: 800, epoch: 6),
            ]
        )
    }

    func testExtendCannotPushASessionPastTheMaximum() {
        let nearMax = Duration.maxSeconds - 60
        let result = plan(awakeUntil(remaining: nearMax, epoch: 5), .extend(seconds: 3600))

        XCTAssertEqual(
            result.effects.first,
            .spawn(argv: ["-d", "-i", "-t", String(Duration.maxSeconds), "-w", "4242"], epoch: 6)
        )
        XCTAssertTrue(result.effects.contains(.armScheduler(seconds: Duration.maxSeconds, epoch: 6)))
        XCTAssertTrue(result.effects.contains(.scheduleNotification(seconds: Duration.maxSeconds, epoch: 6)))
    }

    func testRepeatedExtendsSaturateAtTheMaximumRatherThanAccumulating() {
        var state = awakeUntil(remaining: Duration.maxSeconds, epoch: 1)
        for _ in 0..<3 {
            state = plan(state, .extend(seconds: Duration.maxSeconds)).nextState
        }
        guard case .awakeUntil(let deadline, _, _) = state else {
            return XCTFail("expected a timed session")
        }
        XCTAssertEqual(deadline.secondsRemaining(since: MonoInstant(nanos: 0)), Duration.maxSeconds)
    }

    func testExtendOfAnAlreadyExpiredDeadlineStartsFromZeroRemaining() {
        // Monotonic-remaining is clamped at zero, so extending a session whose
        // deadline has passed grants exactly the extension — never a negative base.
        let result = plan(awakeUntil(remaining: 0, epoch: 5, now: 0), .extend(seconds: 300), ctx(now: 900))
        XCTAssertEqual(
            result.effects.first,
            .spawn(argv: ["-d", "-i", "-t", "300", "-w", "4242"], epoch: 6)
        )
    }

    // MARK: - Assertion flags changed mid-session

    func testFlagsChangedWhileIdleIsANoOp() {
        let result = plan(.idle, .flagsChanged)
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(result.effects, [])
    }

    func testFlagsChangedRespawnsAnIndefiniteSessionWithTheNewArgv() {
        let context = ctx(flags: .allowDisplaySleep)
        let result = plan(.awakeIndefinite(epoch: 3), .flagsChanged, context)

        XCTAssertEqual(result.nextState, .awakeIndefinite(epoch: 4))
        XCTAssertEqual(
            result.effects,
            [
                .spawn(argv: ["-i", "-w", "4242"], epoch: 4),
                .clearTerminationHandler(epoch: 3),
                .stop(epoch: 3),
            ]
        )
    }

    func testFlagsChangedRespawnsATimedSessionWithoutMovingTheDeadline() {
        let state = awakeUntil(remaining: 1200, epoch: 3)
        let result = plan(state, .flagsChanged, ctx(flags: .allowDisplaySleep))

        guard case .awakeUntil(let deadline, _, let epoch) = result.nextState,
            case .awakeUntil(let originalDeadline, _, _) = state
        else {
            return XCTFail("expected a timed session")
        }
        XCTAssertEqual(deadline, originalDeadline, "the countdown moved")
        XCTAssertEqual(epoch, 4)
        XCTAssertEqual(
            result.effects,
            [
                .spawn(argv: ["-i", "-t", "1200", "-w", "4242"], epoch: 4),
                .clearTerminationHandler(epoch: 3),
                .stop(epoch: 3),
                .cancelScheduler(epoch: 3),
                .armScheduler(seconds: 1200, epoch: 4),
                .cancelNotification(epoch: 3),
                .scheduleNotification(seconds: 1200, epoch: 4),
            ]
        )
    }

    func testFlagsChangedSpawnsBeforeStoppingTheOldChild() {
        let result = plan(.awakeIndefinite(epoch: 1), .flagsChanged)
        guard case .spawn = result.effects.first else {
            return XCTFail("the handoff must spawn before it stops (ADR 0013)")
        }
    }

    // MARK: - Tick

    func testTickFromIdleIsNoOp() {
        let result = plan(.idle, .tick)
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(result.effects, [])
    }

    func testTickPublishesRemaining() {
        let result = plan(awakeUntil(remaining: 300, epoch: 4), .tick)
        assertAwakeUntil(result.nextState, epoch: 4)
        XCTAssertEqual(result.effects, [.publishRemaining(seconds: 300)])
    }

    // MARK: - Scheduler expiry (epoch-deduplicated)

    func testSchedulerExpiredWhenIdleIsNoOp() {
        let result = plan(.idle, .schedulerExpired(epoch: 1))
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(result.effects, [])
    }

    func testSchedulerExpiredStaleEpochIgnored() {
        let result = plan(awakeUntil(remaining: 10, epoch: 5), .schedulerExpired(epoch: 9))
        assertAwakeUntil(result.nextState, epoch: 5)
        XCTAssertEqual(result.effects, [])
    }

    func testSchedulerExpiredMatchingEndsSession() {
        let result = plan(awakeUntil(remaining: 0, epoch: 5), .schedulerExpired(epoch: 5))
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(
            result.effects,
            [.clearTerminationHandler(epoch: 5), .stop(epoch: 5), .fireEnded(epoch: 5)]
        )
    }

    // MARK: - Engine termination

    func testEngineTerminatedWhenIdleIsNoOp() {
        let result = plan(.idle, .engineTerminated(epoch: 1))
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(result.effects, [])
    }

    func testEngineTerminatedFromIndefiniteMatching() {
        let result = plan(.awakeIndefinite(epoch: 2), .engineTerminated(epoch: 2))
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(result.effects, [])
    }

    func testEngineTerminatedFromIndefiniteStaleIgnored() {
        let result = plan(.awakeIndefinite(epoch: 2), .engineTerminated(epoch: 9))
        XCTAssertEqual(result.nextState, .awakeIndefinite(epoch: 2))
        XCTAssertEqual(result.effects, [])
    }

    func testEngineTerminatedFromTimedMatching() {
        let result = plan(awakeUntil(remaining: 50, epoch: 5), .engineTerminated(epoch: 5))
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(
            result.effects,
            [.cancelScheduler(epoch: 5), .cancelNotification(epoch: 5), .fireEnded(epoch: 5)]
        )
    }

    func testEngineTerminatedFromTimedStaleIgnored() {
        let result = plan(awakeUntil(remaining: 50, epoch: 5), .engineTerminated(epoch: 9))
        assertAwakeUntil(result.nextState, epoch: 5)
        XCTAssertEqual(result.effects, [])
    }

    // MARK: - Low battery

    func testLowPowerWhenIdleIsNoOp() {
        let result = plan(.idle, .lowPower(lowBattery))
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(result.effects, [])
    }

    func testLowPowerAutoOffFromIndefinite() {
        let result = plan(.awakeIndefinite(epoch: 2), .lowPower(lowBattery))
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(result.effects, [.clearTerminationHandler(epoch: 2), .stop(epoch: 2), .notifyAutoOff])
    }

    func testLowPowerAutoOffFromTimed() {
        let result = plan(awakeUntil(remaining: 100, epoch: 3), .lowPower(lowBattery))
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(
            result.effects,
            [
                .clearTerminationHandler(epoch: 3),
                .cancelScheduler(epoch: 3),
                .stop(epoch: 3),
                .cancelNotification(epoch: 3),
                .notifyAutoOff,
            ]
        )
    }

    func testLowPowerWithHealthyBatteryIsNoOp() {
        let result = plan(.awakeIndefinite(epoch: 2), .lowPower(highBattery))
        XCTAssertEqual(result.nextState, .awakeIndefinite(epoch: 2))
        XCTAssertEqual(result.effects, [])
    }

    func testLowPowerWhenDisarmedIsNoOp() {
        let result = plan(.awakeIndefinite(epoch: 2), .lowPower(lowBattery), ctx(armed: false))
        XCTAssertEqual(result.nextState, .awakeIndefinite(epoch: 2))
        XCTAssertEqual(result.effects, [])
    }

    // MARK: - Sleep / wake

    func testDidWakeWhenIdleIsNoOp() {
        let result = plan(.idle, .didWake)
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(result.effects, [])
    }

    func testDidWakeExpiredDuringSleepEndsSession() {
        let result = plan(awakeUntil(remaining: 0, epoch: 5), .didWake)
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(
            result.effects,
            [
                .clearTerminationHandler(epoch: 5),
                .stop(epoch: 5),
                .cancelScheduler(epoch: 5),
                .cancelNotification(epoch: 5),
                .fireEnded(epoch: 5),
            ]
        )
    }

    func testDidWakeWithTimeLeftRespawnsWithCorrectedTimeout() {
        let result = plan(awakeUntil(remaining: 200, epoch: 5), .didWake)
        assertAwakeUntil(result.nextState, epoch: 6)
        XCTAssertEqual(
            result.effects,
            [
                .spawn(argv: ["-d", "-i", "-t", "200", "-w", "4242"], epoch: 6),
                .clearTerminationHandler(epoch: 5),
                .stop(epoch: 5),
                .cancelScheduler(epoch: 5),
                .armScheduler(seconds: 200, epoch: 6),
                .cancelNotification(epoch: 5),
                .scheduleNotification(seconds: 200, epoch: 6),
            ]
        )
    }

    // MARK: - Will sleep & quit

    func testWillSleepIsNoOp() {
        let result = plan(awakeUntil(remaining: 100, epoch: 5), .willSleep)
        assertAwakeUntil(result.nextState, epoch: 5)
        XCTAssertEqual(result.effects, [])
    }

    func testQuitCleansUpLikeDeactivate() {
        let result = plan(awakeUntil(remaining: 100, epoch: 5), .quit)
        XCTAssertEqual(result.nextState, .idle)
        XCTAssertEqual(
            result.effects,
            [
                .clearTerminationHandler(epoch: 5),
                .cancelScheduler(epoch: 5),
                .stop(epoch: 5),
                .cancelNotification(epoch: 5),
            ]
        )
    }
}
