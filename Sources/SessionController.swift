// SessionController.swift
// Applies the pure TransitionPlanner's effects via ports, and holds the small
// amount of imperative glue the planner can't: spawn-failure rollback (ADR 0013),
// epoch-keyed timers, the periodic UI ticker, and battery-arm hysteresis state.
// In coverage. Imports only Foundation.
//
// The port callbacks capture `unowned self`: the controller *owns* its ports, so
// they never outlive it and there is no retain cycle — and no optional-chaining
// branch to leave uncovered.

import Foundation

final class SessionController {
    private let engine: SleepPreventing
    private let clock: MonotonicClock
    private let scheduler: Scheduler
    private let pidProvider: PIDProviding
    private let notifier: Notifying
    private let settings: Settings

    private(set) var state: AwakeState = .idle
    /// The highest session id ever issued. Held here rather than derived from the
    /// state, which carries none while idle — see `PlanContext.lastEpoch`.
    private(set) var lastEpoch: UInt64 = 0
    private var batteryArmed = true
    private var expiryTimer: Cancellable?
    private var ticker: Cancellable?

    /// Output hooks (non-optional with no-op defaults so there is no call branch).
    var onStateChange: (AwakeState) -> Void = { _ in }
    var onRemaining: (Int) -> Void = { _ in }
    var onError: () -> Void = {}
    var onSessionEnded: (UInt64) -> Void = { _ in }

    init(
        engine: SleepPreventing,
        clock: MonotonicClock,
        scheduler: Scheduler,
        pidProvider: PIDProviding,
        notifier: Notifying,
        settings: Settings
    ) {
        self.engine = engine
        self.clock = clock
        self.scheduler = scheduler
        self.pidProvider = pidProvider
        self.notifier = notifier
        self.settings = settings
    }

    func handle(_ event: Event) {
        if case .lowPower(let snapshot) = event,
            BatteryPolicy.shouldRearm(snapshot, lowThreshold: settings.lowBatteryThreshold, margin: Settings.lowBatteryMargin)
        {
            batteryArmed = true
        }
        let context = PlanContext(
            now: clock.nowMono(),
            wallNow: clock.wallNow(),
            pid: pidProvider.currentPID,
            flags: settings.assertionFlags,
            batteryArmed: batteryArmed && settings.autoOffEnabled,
            batteryLowThreshold: settings.lowBatteryThreshold,
            lastEpoch: lastEpoch
        )
        let plan = TransitionPlanner.plan(state: state, event: event, context: context)
        apply(plan)
    }

    private func apply(_ plan: Plan) {
        var spawnFailed = false
        // `.fireEnded` is *planned* mid-list but must be *delivered* after the state
        // commit: a listener that reacts to a session ending (re-offering it to a
        // standing trigger, say) has to observe the idle state, not the one being
        // replaced. Ordering it here rather than at the call site keeps every
        // listener honest by construction.
        var endedEpoch: UInt64?
        for effect in plan.effects {
            switch effect {
            case .spawn(let argv, let epoch):
                // Burn the id even if the spawn then fails, so a failed attempt
                // can never hand its number to the next one.
                lastEpoch = max(lastEpoch, epoch)
                engine.setTerminationHandler(epoch: epoch) { [unowned self] in
                    self.handle(.engineTerminated(epoch: epoch))
                }
                if !engine.start(epoch: epoch, arguments: argv) {
                    engine.setTerminationHandler(epoch: epoch, nil)
                    spawnFailed = true
                }
            case .stop(let epoch):
                engine.stop(epoch: epoch)
            case .clearTerminationHandler(let epoch):
                engine.setTerminationHandler(epoch: epoch, nil)
            case .armScheduler(let seconds, let epoch):
                cancelExpiry()
                expiryTimer = scheduler.schedule(after: seconds) { [unowned self] in
                    self.handle(.schedulerExpired(epoch: epoch))
                }
            case .cancelScheduler:
                cancelExpiry()
            case .scheduleNotification(let seconds, let epoch):
                if settings.notifyOnExpiry {
                    notifier.scheduleEnd(after: seconds, epoch: epoch)
                }
            case .cancelNotification(let epoch):
                notifier.cancelEnd(epoch: epoch)
            case .fireEnded(let epoch):
                endedEpoch = epoch
            case .publishRemaining(let seconds):
                onRemaining(seconds)
            case .notifyAutoOff:
                notifier.notifyAutoOff()
                batteryArmed = false
            }
            if spawnFailed {
                break
            }
        }
        if spawnFailed {
            onError()
            return
        }
        commit(plan.nextState)
        if let endedEpoch {
            onSessionEnded(endedEpoch)
        }
    }

    /// Publish only genuine transitions. Most events (`.tick` at 1 Hz, `.willSleep`,
    /// stale epoch callbacks, no-op activations) plan an unchanged state, and
    /// re-publishing those would drive a needless SwiftUI invalidation every second.
    private func commit(_ next: AwakeState) {
        if next == state {
            return
        }
        state = next
        updateTicker()
        onStateChange(next)
    }

    private func updateTicker() {
        if case .awakeUntil = state {
            if ticker == nil {
                ticker = scheduler.every(seconds: 1) { [unowned self] in
                    self.handle(.tick)
                }
            }
        } else {
            ticker?.cancel()
            ticker = nil
        }
    }

    private func cancelExpiry() {
        expiryTimer?.cancel()
        expiryTimer = nil
    }
}
