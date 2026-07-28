import XCTest

@testable import NoDozeCore

final class SessionControllerTests: XCTestCase {

    private struct Rig {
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
        return Rig(controller: controller, engine: engine, clock: clock, scheduler: scheduler, notifier: notifier, settings: settings)
    }

    private let low = BatterySnapshot(isPresent: true, isCharging: false, percent: 10)
    private let healthy = BatterySnapshot(isPresent: true, isCharging: false, percent: 80)

    // MARK: - Activation

    func testActivateTimedSpawnsArmsAndStartsTicker() {
        let rig = makeRig()
        rig.controller.handle(.activate(.timed(seconds: 1800)))

        XCTAssertEqual(rig.engine.lastArguments, ["-d", "-i", "-t", "1800", "-w", "4242"])
        XCTAssertEqual(rig.scheduler.scheduledAfter, [1800])
        XCTAssertEqual(rig.scheduler.everySeconds, [1])
        XCTAssertEqual(rig.notifier.scheduledEpochs, [1])
        XCTAssertTrue(rig.engine.hasHandler(epoch: 1))
        XCTAssertTrue(rig.controller.state.isActive)
    }

    func testStartConfirmationFailureStaysIdleAndSurfacesError() {
        let rig = makeRig()
        rig.engine.failingEpochs = [1]
        var errorFired = false
        rig.controller.onError = { errorFired = true }

        rig.controller.handle(.activate(.timed(seconds: 1800)))

        XCTAssertEqual(rig.controller.state, .idle)
        XCTAssertTrue(errorFired)
        XCTAssertEqual(rig.scheduler.scheduledAfter, [])
        XCTAssertEqual(rig.engine.stopped, [])
        XCTAssertFalse(rig.engine.hasHandler(epoch: 1))
        XCTAssertEqual(rig.notifier.scheduledEpochs, [])
    }

    func testDeactivateStopsCancelsAndReturnsIdle() {
        let rig = makeRig()
        rig.controller.handle(.activate(.timed(seconds: 1800)))
        let ticker = rig.scheduler.periodicHandle
        let expiry = rig.scheduler.oneShotHandle

        rig.controller.handle(.deactivate)

        XCTAssertEqual(rig.controller.state, .idle)
        XCTAssertEqual(rig.engine.stopped, [1])
        XCTAssertEqual(rig.notifier.cancelled, [1])
        XCTAssertEqual(ticker?.cancelled, true)
        XCTAssertEqual(expiry?.cancelled, true)
    }

    // MARK: - Ticking & expiry

    func testTickPublishesRemaining() {
        let rig = makeRig()
        var published: [Int] = []
        rig.controller.onRemaining = { published.append($0) }
        rig.controller.handle(.activate(.timed(seconds: 1800)))
        rig.clock.advance(seconds: 100)

        rig.scheduler.fireTick()

        XCTAssertEqual(published, [1700])
    }

    func testExpiryEndsSessionExactlyOnce() {
        let rig = makeRig()
        var ended: [UInt64] = []
        rig.controller.onSessionEnded = { ended.append($0) }
        rig.controller.handle(.activate(.timed(seconds: 1800)))

        rig.scheduler.fireOneShot()
        rig.scheduler.fireOneShot()  // stale; state is idle now

        XCTAssertEqual(rig.controller.state, .idle)
        XCTAssertEqual(ended, [1])
        XCTAssertEqual(rig.engine.stopped, [1])
    }

    func testUnexpectedEngineTerminationCollapsesToIdle() {
        let rig = makeRig()
        rig.controller.handle(.activate(.indefinite))

        rig.engine.fireTermination(epoch: 1)

        XCTAssertEqual(rig.controller.state, .idle)
    }

    // MARK: - Extend handoff

    func testExtendSpawnsBeforeKillAndKeepsSingleTicker() {
        let rig = makeRig()
        rig.controller.handle(.activate(.timed(seconds: 600)))
        rig.clock.advance(seconds: 100)  // 500 remaining

        rig.controller.handle(.extend(seconds: 300))

        XCTAssertEqual(rig.engine.lastArguments, ["-d", "-i", "-t", "800", "-w", "4242"])
        XCTAssertEqual(rig.engine.stopped, [1])
        XCTAssertEqual(rig.scheduler.scheduledAfter, [600, 800])
        XCTAssertEqual(rig.scheduler.everySeconds, [1])  // ticker not restarted
        XCTAssertEqual(rig.notifier.cancelled, [1])
        XCTAssertTrue(rig.controller.state.isActive)
    }

    // MARK: - Notifications gating

    func testNotificationSuppressedWhenSettingOff() {
        let rig = makeRig { $0.notifyOnExpiry = false }
        rig.controller.handle(.activate(.timed(seconds: 1800)))
        XCTAssertEqual(rig.notifier.scheduledEpochs, [])
    }

    // MARK: - Sleep / wake

    func testDidWakeRespawnsWithCorrectedTimeout() {
        let rig = makeRig()
        rig.controller.handle(.activate(.timed(seconds: 1800)))
        rig.clock.advance(seconds: 600)  // 1200 remaining

        rig.controller.handle(.didWake)

        XCTAssertEqual(rig.engine.lastArguments, ["-d", "-i", "-t", "1200", "-w", "4242"])
        XCTAssertEqual(rig.engine.stopped, [1])
        XCTAssertTrue(rig.controller.state.isActive)
    }

    // MARK: - Low battery auto-off with hysteresis

    func testLowBatteryAutoOffHysteresis() {
        let rig = makeRig()
        rig.controller.handle(.activate(.indefinite))

        rig.controller.handle(.lowPower(low))  // auto-off, disarm
        XCTAssertEqual(rig.controller.state, .idle)
        XCTAssertEqual(rig.notifier.autoOffCount, 1)

        rig.controller.handle(.activate(.indefinite))
        rig.controller.handle(.lowPower(low))  // still disarmed → no auto-off
        XCTAssertTrue(rig.controller.state.isActive)
        XCTAssertEqual(rig.notifier.autoOffCount, 1)

        rig.controller.handle(.lowPower(healthy))  // re-arm
        XCTAssertTrue(rig.controller.state.isActive)

        rig.controller.handle(.lowPower(low))  // armed again → auto-off
        XCTAssertEqual(rig.notifier.autoOffCount, 2)
    }

    func testAutoOffDisabledSettingPreventsAutoOff() {
        let rig = makeRig { $0.autoOffEnabled = false }
        rig.controller.handle(.activate(.indefinite))
        rig.controller.handle(.lowPower(low))
        XCTAssertTrue(rig.controller.state.isActive)
        XCTAssertEqual(rig.notifier.autoOffCount, 0)
    }

    // MARK: - Ticker cancel when idle→idle (nil-cancel branch)

    func testDeactivateFromIdleIsHarmless() {
        let rig = makeRig()
        rig.controller.handle(.deactivate)
        XCTAssertEqual(rig.controller.state, .idle)
    }

    // MARK: - State publication

    func testStateIsPublishedOnlyOnRealTransitions() {
        let rig = makeRig()
        var published: [AwakeState] = []
        rig.controller.onStateChange = { published.append($0) }

        rig.controller.handle(.activate(.timed(seconds: 1800)))  // idle → awakeUntil
        rig.scheduler.fireTick()  // no transition
        rig.scheduler.fireTick()  // no transition
        rig.controller.handle(.willSleep)  // no transition
        rig.controller.handle(.schedulerExpired(epoch: 99))  // stale epoch, no transition
        rig.controller.handle(.deactivate)  // awakeUntil → idle
        rig.controller.handle(.deactivate)  // already idle, no transition

        XCTAssertEqual(published.count, 2)
        XCTAssertEqual(published.last, .idle)
    }

    func testReactivatingIndefiniteWhileIndefiniteDoesNotRepublish() {
        let rig = makeRig()
        var published: [AwakeState] = []
        rig.controller.handle(.activate(.indefinite))
        rig.controller.onStateChange = { published.append($0) }

        rig.controller.handle(.activate(.indefinite))

        XCTAssertEqual(published, [])
        XCTAssertEqual(rig.engine.startCalls.count, 1)
    }

    func testSessionEndedIsDeliveredAfterTheStateIsCommitted() {
        // A listener that reacts to a session ending must observe the idle state,
        // not the one being replaced — otherwise it acts on stale information.
        let rig = makeRig()
        var stateWhenEnded: AwakeState?
        rig.controller.onSessionEnded = { [weak controller = rig.controller] _ in
            stateWhenEnded = controller?.state
        }
        rig.controller.handle(.activate(.timed(seconds: 1800)))

        rig.scheduler.fireOneShot()

        XCTAssertEqual(stateWhenEnded, .idle)
    }

    // MARK: - Epoch monotonicity

    func testEpochsKeepCountingAcrossIdleGaps() {
        // Ids used to restart at 1 after every stop, because they were derived from
        // a state that carries none while idle. A late callback from a previous
        // session could then alias a new one.
        let rig = makeRig()
        var epochs: [UInt64] = []

        for _ in 0..<3 {
            rig.controller.handle(.activate(.indefinite))
            epochs.append(rig.controller.state.epoch ?? 0)
            rig.controller.handle(.deactivate)
        }

        XCTAssertEqual(epochs, [1, 2, 3])
        XCTAssertEqual(rig.controller.lastEpoch, 3)
    }

    func testAFailedSpawnStillBurnsItsEpoch() {
        let rig = makeRig()
        rig.engine.failingEpochs = [1]

        rig.controller.handle(.activate(.indefinite))  // fails
        XCTAssertEqual(rig.controller.state, .idle)
        XCTAssertEqual(rig.controller.lastEpoch, 1)

        rig.controller.handle(.activate(.indefinite))  // succeeds under a fresh id
        XCTAssertEqual(rig.controller.state.epoch, 2)
    }

    func testAStaleCallbackFromAPreviousSessionCannotAliasTheCurrentOne() {
        let rig = makeRig()
        rig.controller.handle(.activate(.timed(seconds: 1800)))  // epoch 1
        rig.controller.handle(.deactivate)
        rig.controller.handle(.activate(.timed(seconds: 1800)))  // epoch 2

        // A callback the first session left in flight.
        rig.controller.handle(.schedulerExpired(epoch: 1))
        rig.controller.handle(.engineTerminated(epoch: 1))

        XCTAssertTrue(rig.controller.state.isActive, "a stale epoch-1 callback ended the epoch-2 session")
        XCTAssertEqual(rig.controller.state.epoch, 2)
    }

    // MARK: - Default callbacks (exercise the no-op defaults)

    func testDefaultCallbacksAreExercised() {
        let rig = makeRig()
        rig.controller.handle(.activate(.timed(seconds: 1800)))  // default onStateChange
        rig.scheduler.fireTick()  // default onRemaining
        rig.scheduler.fireOneShot()  // default onSessionEnded
        XCTAssertEqual(rig.controller.state, .idle)
    }

    func testDefaultErrorCallbackIsExercised() {
        let rig = makeRig()
        rig.engine.failingEpochs = [1]
        rig.controller.handle(.activate(.timed(seconds: 1800)))  // default onError
        XCTAssertEqual(rig.controller.state, .idle)
    }
}
