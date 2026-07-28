import XCTest

@testable import NoDozeCore

/// The intent layer: ordering rules between manual control and automatic triggers.
/// These were previously in AppViewModel, outside the coverage boundary, where the
/// two subtle rules below were verified by nothing.
final class SessionCoordinatorTests: XCTestCase {

    private struct Rig {
        let coordinator: SessionCoordinator
        let controller: SessionController
        let engine: FakeEngine
        let clock: FakeClock
        let scheduler: FakeScheduler
        let notifier: FakeNotifier
        let settings: Settings
    }

    private func makeRig(_ configure: ((Settings) -> Void)? = nil) -> Rig {
        let engine = FakeEngine()
        let clock = FakeClock()
        let scheduler = FakeScheduler()
        let notifier = FakeNotifier()
        let settings = Settings(store: FakeKeyValueStore())
        configure?(settings)
        let controller = SessionController(
            engine: engine,
            clock: clock,
            scheduler: scheduler,
            pidProvider: FakePID(4242),
            notifier: notifier,
            settings: settings
        )
        let coordinator = SessionCoordinator(controller: controller, settings: settings, scheduler: scheduler)
        return Rig(
            coordinator: coordinator,
            controller: controller,
            engine: engine,
            clock: clock,
            scheduler: scheduler,
            notifier: notifier,
            settings: settings
        )
    }

    // MARK: - Manual intents

    func testToggleActivatesIndefinitelyThenStops() {
        let rig = makeRig()

        rig.coordinator.toggle()
        XCTAssertTrue(rig.coordinator.isActive)
        XCTAssertEqual(rig.engine.lastArguments, ["-d", "-i", "-w", "4242"])

        rig.coordinator.toggle()
        XCTAssertFalse(rig.coordinator.isActive)
        XCTAssertEqual(rig.engine.stopped, [1])
    }

    func testActivateRecordsTheSessionForRestore() {
        let rig = makeRig()
        rig.coordinator.activate(.timed(seconds: 1800))
        XCTAssertEqual(rig.settings.lastSession, .timed(seconds: 1800))
    }

    func testActivateMinutesClampsAndReportsTheSeconds() {
        let rig = makeRig()
        XCTAssertEqual(rig.coordinator.activateMinutes(30), 1800)
        XCTAssertEqual(rig.engine.lastArguments, ["-d", "-i", "-t", "1800", "-w", "4242"])
    }

    func testActivateMinutesRejectsNonPositiveAndOverflow() {
        let rig = makeRig()
        XCTAssertNil(rig.coordinator.activateMinutes(0))
        XCTAssertNil(rig.coordinator.activateMinutes(-5))
        XCTAssertNil(rig.coordinator.activateMinutes(Int.max))
        XCTAssertFalse(rig.coordinator.isActive)
        XCTAssertEqual(rig.engine.startCalls, [])
    }

    func testExtendAppliesAndRejectsThroughTheSharedBoundary() {
        let rig = makeRig()
        rig.coordinator.activateMinutes(10)
        rig.clock.advance(seconds: 100)

        rig.coordinator.extend(minutes: 5)
        rig.scheduler.fireDebounce()
        XCTAssertEqual(rig.engine.lastArguments, ["-d", "-i", "-t", "800", "-w", "4242"])

        rig.coordinator.extend(minutes: 0)  // rejected before it can be queued
        rig.scheduler.fireDebounce()
        XCTAssertEqual(rig.engine.startCalls.count, 2)
    }

    func testQuitEndsTheSession() {
        let rig = makeRig()
        rig.coordinator.activate(.indefinite)
        rig.coordinator.quit()
        XCTAssertFalse(rig.coordinator.isActive)
        XCTAssertEqual(rig.engine.stopped, [1])
    }

    // MARK: - Extend debounce (RFC 0001 §6.1 F6)

    func testRapidExtendsCoalesceIntoOneHandoff() {
        let rig = makeRig()
        rig.coordinator.activateMinutes(10)  // 600s
        let spawnsBefore = rig.engine.startCalls.count

        rig.coordinator.extend(minutes: 15)
        rig.coordinator.extend(minutes: 15)
        rig.coordinator.extend(minutes: 30)
        XCTAssertEqual(rig.engine.startCalls.count, spawnsBefore, "no handoff before the window closes")

        rig.scheduler.fireDebounce()

        XCTAssertEqual(rig.engine.startCalls.count, spawnsBefore + 1, "five taps should churn one child, not five")
        XCTAssertEqual(rig.engine.lastArguments, ["-d", "-i", "-t", "4200", "-w", "4242"])  // 600 + 3600
    }

    func testEachExtendRestartsTheDebounceWindow() {
        let rig = makeRig()
        rig.coordinator.activateMinutes(10)

        rig.coordinator.extend(minutes: 5)
        let firstHandle = rig.scheduler.debounceHandle
        rig.coordinator.extend(minutes: 5)

        XCTAssertEqual(firstHandle?.cancelled, true)
        XCTAssertEqual(rig.scheduler.debouncedMilliseconds, [250, 250])
    }

    func testDebouncedExtendsStillRespectTheSessionCeiling() {
        let rig = makeRig()
        rig.coordinator.activateMinutes(Duration.maxSeconds / 60)

        for _ in 0..<5 {
            rig.coordinator.extend(minutes: 600)
        }
        rig.scheduler.fireDebounce()

        XCTAssertEqual(rig.engine.lastArguments, ["-d", "-i", "-t", String(Duration.maxSeconds), "-w", "4242"])
    }

    func testAFlushWithNothingPendingIsHarmless() {
        let rig = makeRig()
        rig.coordinator.activateMinutes(10)
        let spawns = rig.engine.startCalls.count

        rig.coordinator.extend(minutes: 5)
        rig.scheduler.fireDebounce()
        rig.scheduler.fireDebounce()  // window fires again with nothing queued

        XCTAssertEqual(rig.engine.startCalls.count, spawns + 1)
    }

    /// A scripted extend has no tap-repeat problem and a caller expects it to have
    /// landed by the time the URL is handled.
    func testAScriptedExtendAppliesImmediately() {
        let rig = makeRig()
        rig.coordinator.activateMinutes(10)

        rig.coordinator.apply(route: .extend(seconds: 300))

        XCTAssertEqual(rig.engine.lastArguments, ["-d", "-i", "-t", "900", "-w", "4242"])
    }

    // MARK: - Route dispatch

    func testRouteDispatch() {
        let rig = makeRig()

        rig.coordinator.apply(route: .none)
        XCTAssertFalse(rig.coordinator.isActive)

        rig.coordinator.apply(route: .activateTimed(seconds: 600))
        XCTAssertEqual(rig.engine.lastArguments, ["-d", "-i", "-t", "600", "-w", "4242"])

        rig.coordinator.apply(route: .extend(seconds: 300))
        XCTAssertEqual(rig.engine.lastArguments, ["-d", "-i", "-t", "900", "-w", "4242"])

        rig.coordinator.apply(route: .stop)
        XCTAssertFalse(rig.coordinator.isActive)

        rig.coordinator.apply(route: .activateIndefinite)
        XCTAssertTrue(rig.coordinator.isActive)

        rig.coordinator.apply(route: .toggle)
        XCTAssertFalse(rig.coordinator.isActive)
    }

    // MARK: - System events

    func testSystemEventsReachTheController() {
        let rig = makeRig()
        rig.coordinator.activateMinutes(30)
        rig.clock.advance(seconds: 600)

        rig.coordinator.systemWillSleep()
        XCTAssertTrue(rig.coordinator.isActive)

        rig.coordinator.systemDidWake()
        XCTAssertEqual(rig.engine.lastArguments, ["-d", "-i", "-t", "1200", "-w", "4242"])

        rig.coordinator.powerChanged(BatterySnapshot(isPresent: true, isCharging: false, percent: 5))
        XCTAssertFalse(rig.coordinator.isActive)
        XCTAssertEqual(rig.notifier.autoOffCount, 1)
    }

    // MARK: - Settings applied to a running session

    func testChangingAssertionFlagsRespawnsARunningSession() {
        let rig = makeRig()
        rig.coordinator.activate(.indefinite)
        XCTAssertEqual(rig.engine.lastArguments, ["-d", "-i", "-w", "4242"])

        rig.settings.allowDisplaySleep = true
        rig.coordinator.assertionFlagsChanged()

        XCTAssertEqual(rig.engine.lastArguments, ["-i", "-w", "4242"])
        XCTAssertEqual(rig.engine.stopped, [1], "the old child should be stopped after the new one starts")
        XCTAssertTrue(rig.coordinator.isActive)
    }

    func testChangingFlagsKeepsTheRemainingTime() {
        let rig = makeRig()
        rig.coordinator.activateMinutes(30)
        rig.clock.advance(seconds: 600)  // 1200 remaining

        rig.settings.preventDiskIdle = true
        rig.coordinator.assertionFlagsChanged()

        XCTAssertEqual(rig.engine.lastArguments, ["-d", "-i", "-m", "-t", "1200", "-w", "4242"])
    }

    func testChangingFlagsWhileIdleDoesNothing() {
        let rig = makeRig()
        rig.settings.clamshellAC = true
        rig.coordinator.assertionFlagsChanged()

        XCTAssertFalse(rig.coordinator.isActive)
        XCTAssertEqual(rig.engine.startCalls, [])
    }

    // MARK: - Restore at launch

    func testRestoreIsSkippedWhenDisabledOrEmpty() {
        let disabled = makeRig { $0.lastSession = .indefinite }
        disabled.coordinator.restoreLastSessionIfEnabled()
        XCTAssertFalse(disabled.coordinator.isActive)

        let nothingStored = makeRig { $0.restoreLastSession = true }
        nothingStored.coordinator.restoreLastSessionIfEnabled()
        XCTAssertFalse(nothingStored.coordinator.isActive)
    }

    func testRestoreActivatesAsAManuallyHeldSession() {
        let rig = makeRig {
            $0.restoreLastSession = true
            $0.lastSession = .timed(seconds: 1800)
        }
        rig.coordinator.restoreLastSessionIfEnabled()

        XCTAssertEqual(rig.engine.lastArguments, ["-d", "-i", "-t", "1800", "-w", "4242"])
        // Manually held: a trigger demand dropping must not stop it.
        rig.coordinator.runningAppsChanged([])
        XCTAssertTrue(rig.coordinator.isActive)
    }

    // MARK: - Automatic triggers

    func testWatchedAppStartsAndStopsATriggerHeldSession() {
        let rig = makeRig { $0.triggerApps = ["us.zoom.xos"] }

        rig.coordinator.runningAppsChanged(["us.zoom.xos"])
        XCTAssertTrue(rig.coordinator.isActive)
        XCTAssertTrue(rig.coordinator.hasTriggerDemand)

        rig.coordinator.runningAppsChanged(["com.apple.finder"])
        XCTAssertFalse(rig.coordinator.isActive)
        XCTAssertFalse(rig.coordinator.hasTriggerDemand)
    }

    func testExternalDisplayTrigger() {
        let rig = makeRig { $0.triggerOnExternalDisplay = true }

        rig.coordinator.externalDisplayChanged(true)
        XCTAssertTrue(rig.coordinator.isActive)

        rig.coordinator.externalDisplayChanged(false)
        XCTAssertFalse(rig.coordinator.isActive)
    }

    func testATriggerNeverStopsAManuallyHeldSession() {
        let rig = makeRig { $0.triggerApps = ["us.zoom.xos"] }
        rig.coordinator.runningAppsChanged(["us.zoom.xos"])
        rig.coordinator.activate(.indefinite)  // user takes ownership

        rig.coordinator.runningAppsChanged([])

        XCTAssertTrue(rig.coordinator.isActive)
    }

    // MARK: - The two subtle ordering rules

    /// Rule 1: a manual stop settles its suppression BEFORE the controller ends the
    /// session, because ending it synchronously re-evaluates triggers. With the old
    /// ordering the demand was still standing and the stop undid itself.
    func testManualStopIsNotUndoneByTheTriggerReEvaluationItCauses() {
        let rig = makeRig { $0.triggerApps = ["us.zoom.xos"] }
        rig.coordinator.runningAppsChanged(["us.zoom.xos"])
        XCTAssertTrue(rig.coordinator.isActive)

        rig.coordinator.stop()

        XCTAssertFalse(rig.coordinator.isActive, "the stop re-activated itself")
        // The suppression lifts only once the demand clears.
        rig.coordinator.runningAppsChanged([])
        rig.coordinator.runningAppsChanged(["us.zoom.xos"])
        XCTAssertTrue(rig.coordinator.isActive)
    }

    func testToggleOffIsNotUndoneEither() {
        let rig = makeRig { $0.triggerApps = ["us.zoom.xos"] }
        rig.coordinator.runningAppsChanged(["us.zoom.xos"])

        rig.coordinator.toggle()

        XCTAssertFalse(rig.coordinator.isActive, "the hotkey toggle-off re-activated itself")
    }

    /// Rule 2: a session that ends on its own hands back to a still-standing trigger.
    /// Before this existed, the Mac slept while the watched app was still running.
    func testAnExpiringSessionHandsBackToAStandingTrigger() {
        let rig = makeRig { $0.triggerApps = ["us.zoom.xos"] }
        rig.coordinator.runningAppsChanged(["us.zoom.xos"])
        rig.coordinator.activateMinutes(30)  // user overrides with a timed session
        XCTAssertTrue(rig.coordinator.isTimedSessionForTest)

        rig.scheduler.fireOneShot()  // the timed session expires

        XCTAssertTrue(rig.coordinator.isActive, "the trigger was left unserved")
        XCTAssertFalse(rig.coordinator.isTimedSessionForTest, "the hand-back should be indefinite")
    }

    func testAnEngineDeathAlsoHandsBackToAStandingTrigger() {
        let rig = makeRig { $0.triggerApps = ["us.zoom.xos"] }
        rig.coordinator.runningAppsChanged(["us.zoom.xos"])
        rig.coordinator.activateMinutes(30)

        rig.engine.fireTermination(epoch: 2)  // the child dies unexpectedly

        XCTAssertTrue(rig.coordinator.isActive)
    }

    /// The corollary that makes rule 2 safe: low-battery auto-off plans no
    /// `.fireEnded`, so a standing trigger cannot resurrect the session the battery
    /// policy just killed.
    func testLowBatteryAutoOffIsNotUndoneByAStandingTrigger() {
        let rig = makeRig { $0.triggerApps = ["us.zoom.xos"] }
        rig.coordinator.runningAppsChanged(["us.zoom.xos"])
        XCTAssertTrue(rig.coordinator.isActive)

        rig.coordinator.powerChanged(BatterySnapshot(isPresent: true, isCharging: false, percent: 5))

        XCTAssertFalse(rig.coordinator.isActive, "auto-off was undone; the battery is not being spared")
        XCTAssertEqual(rig.notifier.autoOffCount, 1)
    }

    /// A hand-back must not fire when nothing is demanding awake.
    func testAnExpiringSessionStaysIdleWithNoTriggerDemand() {
        let rig = makeRig()
        rig.coordinator.activateMinutes(30)

        rig.scheduler.fireOneShot()

        XCTAssertFalse(rig.coordinator.isActive)
    }

    // MARK: - Output hooks

    func testHooksForwardStateRemainingAndFailure() {
        let rig = makeRig()
        var states: [AwakeState] = []
        var remaining: [Int] = []
        var failures = 0
        rig.coordinator.onStateChange = { states.append($0) }
        rig.coordinator.onRemaining = { remaining.append($0) }
        rig.coordinator.onStartFailure = { failures += 1 }

        rig.coordinator.activateMinutes(30)
        rig.clock.advance(seconds: 60)
        rig.scheduler.fireTick()
        XCTAssertEqual(states.count, 1)
        XCTAssertEqual(remaining, [1740])

        rig.coordinator.stop()
        rig.engine.failingEpochs = [2]  // ids keep counting across the idle gap
        rig.coordinator.activate(.indefinite)
        XCTAssertEqual(failures, 1)
    }

    func testDefaultHooksAreExercised() {
        let rig = makeRig()
        rig.coordinator.activateMinutes(30)  // default onStateChange
        rig.scheduler.fireTick()  // default onRemaining
        rig.coordinator.stop()
        rig.engine.failingEpochs = [2]
        rig.coordinator.activate(.indefinite)  // default onStartFailure
        XCTAssertFalse(rig.coordinator.isActive)
    }
}

extension SessionCoordinator {
    /// Test-only view of whether the current session is timed.
    var isTimedSessionForTest: Bool {
        if case .awakeUntil = state {
            return true
        }
        return false
    }
}
