// TransitionPlanner.swift
// The pure heart of NoDoze: plan(state, event, context) -> Plan. Every ordering,
// handoff, dedup, and reconciliation decision lives here so it is 100%-covered
// (ADR 0012). The SessionController is a thin applier; the shims have no logic.
// In coverage. Imports only Foundation.

import Foundation

/// Read-only inputs a transition needs from the impure world.
struct PlanContext {
    let now: MonoInstant
    let wallNow: Date
    let pid: Int32
    let flags: AssertionFlags
    /// Whether low-battery auto-off is currently armed (hysteresis state lives in the controller).
    let batteryArmed: Bool
    let batteryLowThreshold: Int
    /// The highest session id ever issued, carried by the controller.
    ///
    /// The state alone cannot supply this: `.idle` holds no epoch, so deriving the
    /// next id from the state restarted numbering at 1 after every stop, and a
    /// late callback from a previous session could alias a new one. Epochs are
    /// documented as monotonically increasing, so this makes them so.
    var lastEpoch: UInt64 = 0
}

enum TransitionPlanner {

    static func plan(state: AwakeState, event: Event, context ctx: PlanContext) -> Plan {
        switch event {
        case .activate(let mode):
            return activate(state, mode, ctx)
        case .toggle:
            return state.isActive ? deactivate(state) : activate(state, .indefinite, ctx)
        case .deactivate:
            return deactivate(state)
        case .extend(let seconds):
            return extend(state, seconds, ctx)
        case .tick:
            return tick(state, ctx)
        case .schedulerExpired(let epoch):
            return schedulerExpired(state, epoch)
        case .engineTerminated(let epoch):
            return engineTerminated(state, epoch)
        case .lowPower(let snapshot):
            return lowPower(state, snapshot, ctx)
        case .didWake:
            return didWake(state, ctx)
        case .willSleep:
            return Plan(nextState: state, effects: [])
        case .flagsChanged:
            return flagsChanged(state, ctx)
        case .quit:
            return deactivate(state)
        }
    }

    // MARK: - Activation

    private static func activate(_ state: AwakeState, _ mode: AwakeMode, _ ctx: PlanContext) -> Plan {
        switch mode {
        case .indefinite:
            return activateIndefinite(state, ctx)
        case .timed(let seconds):
            guard let clamped = Duration.clamp(seconds) else {
                return Plan(nextState: state, effects: [])
            }
            return activateTimed(state, clamped, ctx)
        }
    }

    private static func activateIndefinite(_ state: AwakeState, _ ctx: PlanContext) -> Plan {
        let argv = caffeinateArguments(flags: ctx.flags, seconds: nil, pid: ctx.pid)
        switch state {
        case .idle:
            let epoch = newEpoch(state, ctx)
            return Plan(nextState: .awakeIndefinite(epoch: epoch), effects: [.spawn(argv: argv, epoch: epoch)])
        case .awakeIndefinite:
            return Plan(nextState: state, effects: [])
        case .awakeUntil(_, _, let old):
            let epoch = newEpoch(state, ctx)
            return Plan(
                nextState: .awakeIndefinite(epoch: epoch),
                effects: [
                    .spawn(argv: argv, epoch: epoch),
                    .clearTerminationHandler(epoch: old),
                    .stop(epoch: old),
                    .cancelScheduler(epoch: old),
                    .cancelNotification(epoch: old),
                ]
            )
        }
    }

    private static func activateTimed(_ state: AwakeState, _ seconds: Int, _ ctx: PlanContext) -> Plan {
        let epoch = newEpoch(state, ctx)
        let argv = caffeinateArguments(flags: ctx.flags, seconds: seconds, pid: ctx.pid)
        let next = timedState(seconds: seconds, epoch: epoch, ctx: ctx)
        switch state {
        case .idle:
            return Plan(
                nextState: next,
                effects: [
                    .spawn(argv: argv, epoch: epoch),
                    .armScheduler(seconds: seconds, epoch: epoch),
                    .scheduleNotification(seconds: seconds, epoch: epoch),
                ]
            )
        case .awakeIndefinite(let old):
            return Plan(
                nextState: next,
                effects: [
                    .spawn(argv: argv, epoch: epoch),
                    .clearTerminationHandler(epoch: old),
                    .stop(epoch: old),
                    .armScheduler(seconds: seconds, epoch: epoch),
                    .scheduleNotification(seconds: seconds, epoch: epoch),
                ]
            )
        case .awakeUntil(_, _, let old):
            return Plan(
                nextState: next,
                effects: [
                    .spawn(argv: argv, epoch: epoch),
                    .clearTerminationHandler(epoch: old),
                    .stop(epoch: old),
                    .cancelScheduler(epoch: old),
                    .armScheduler(seconds: seconds, epoch: epoch),
                    .cancelNotification(epoch: old),
                    .scheduleNotification(seconds: seconds, epoch: epoch),
                ]
            )
        }
    }

    // MARK: - Deactivation

    private static func deactivate(_ state: AwakeState) -> Plan {
        switch state {
        case .idle:
            return Plan(nextState: state, effects: [])
        case .awakeIndefinite(let epoch):
            return Plan(nextState: .idle, effects: [.clearTerminationHandler(epoch: epoch), .stop(epoch: epoch)])
        case .awakeUntil(_, _, let epoch):
            return Plan(
                nextState: .idle,
                effects: [
                    .clearTerminationHandler(epoch: epoch),
                    .cancelScheduler(epoch: epoch),
                    .stop(epoch: epoch),
                    .cancelNotification(epoch: epoch),
                ]
            )
        }
    }

    // MARK: - Extend

    private static func extend(_ state: AwakeState, _ seconds: Int, _ ctx: PlanContext) -> Plan {
        guard case .awakeUntil(let deadline, _, let old) = state else {
            return Plan(nextState: state, effects: [])
        }
        guard let clamped = Duration.clamp(seconds) else {
            return Plan(nextState: state, effects: [])
        }
        let epoch = newEpoch(state, ctx)
        // The new remaining goes through the shared overflow-safe boundary, so no
        // amount of extending can push a single session past `Duration.maxSeconds`
        // — the same ceiling `activate` already enforces via `Duration.clamp`.
        let remaining = Duration.add(deadline.secondsRemaining(since: ctx.now), clamped)
        let newDeadline = ctx.now.adding(seconds: remaining)
        let display = ctx.wallNow.addingTimeInterval(TimeInterval(remaining))
        let argv = caffeinateArguments(flags: ctx.flags, seconds: remaining, pid: ctx.pid)
        return Plan(
            nextState: .awakeUntil(deadline: newDeadline, displayDeadline: display, epoch: epoch),
            effects: [
                .spawn(argv: argv, epoch: epoch),
                .clearTerminationHandler(epoch: old),
                .stop(epoch: old),
                .cancelScheduler(epoch: old),
                .armScheduler(seconds: remaining, epoch: epoch),
                .cancelNotification(epoch: old),
                .scheduleNotification(seconds: remaining, epoch: epoch),
            ]
        )
    }

    // MARK: - Tick

    private static func tick(_ state: AwakeState, _ ctx: PlanContext) -> Plan {
        guard case .awakeUntil(let deadline, _, _) = state else {
            return Plan(nextState: state, effects: [])
        }
        let remaining = deadline.secondsRemaining(since: ctx.now)
        return Plan(nextState: state, effects: [.publishRemaining(seconds: remaining)])
    }

    // MARK: - Expiry & termination (epoch-deduplicated)

    private static func schedulerExpired(_ state: AwakeState, _ epoch: UInt64) -> Plan {
        guard case .awakeUntil(_, _, let current) = state else {
            return Plan(nextState: state, effects: [])
        }
        if current != epoch {
            return Plan(nextState: state, effects: [])
        }
        return Plan(
            nextState: .idle,
            effects: [.clearTerminationHandler(epoch: current), .stop(epoch: current), .fireEnded(epoch: current)]
        )
    }

    private static func engineTerminated(_ state: AwakeState, _ epoch: UInt64) -> Plan {
        switch state {
        case .idle:
            return Plan(nextState: state, effects: [])
        case .awakeIndefinite(let current):
            if current == epoch {
                return Plan(nextState: .idle, effects: [])
            }
            return Plan(nextState: state, effects: [])
        case .awakeUntil(_, _, let current):
            if current == epoch {
                return Plan(
                    nextState: .idle,
                    effects: [.cancelScheduler(epoch: current), .cancelNotification(epoch: current), .fireEnded(epoch: current)]
                )
            }
            return Plan(nextState: state, effects: [])
        }
    }

    // MARK: - Low battery

    private static func lowPower(_ state: AwakeState, _ snapshot: BatterySnapshot, _ ctx: PlanContext) -> Plan {
        guard state.isActive, ctx.batteryArmed, BatteryPolicy.shouldAutoOff(snapshot, lowThreshold: ctx.batteryLowThreshold) else {
            return Plan(nextState: state, effects: [])
        }
        var effects = deactivate(state).effects
        effects.append(.notifyAutoOff)
        return Plan(nextState: .idle, effects: effects)
    }

    // MARK: - Assertion flags changed mid-session

    /// `caffeinate` fixes its assertions at spawn, so adopting a settings change
    /// means re-spawning. Same spawn-before-kill handoff as extend (ADR 0013), and
    /// the deadline is carried over untouched — only the argv changes, so the
    /// countdown must not move.
    private static func flagsChanged(_ state: AwakeState, _ ctx: PlanContext) -> Plan {
        let epoch = newEpoch(state, ctx)
        switch state {
        case .idle:
            return Plan(nextState: state, effects: [])
        case .awakeIndefinite(let old):
            let argv = caffeinateArguments(flags: ctx.flags, seconds: nil, pid: ctx.pid)
            return Plan(
                nextState: .awakeIndefinite(epoch: epoch),
                effects: [
                    .spawn(argv: argv, epoch: epoch),
                    .clearTerminationHandler(epoch: old),
                    .stop(epoch: old),
                ]
            )
        case .awakeUntil(let deadline, let display, let old):
            let remaining = deadline.secondsRemaining(since: ctx.now)
            let argv = caffeinateArguments(flags: ctx.flags, seconds: remaining, pid: ctx.pid)
            return Plan(
                nextState: .awakeUntil(deadline: deadline, displayDeadline: display, epoch: epoch),
                effects: [
                    .spawn(argv: argv, epoch: epoch),
                    .clearTerminationHandler(epoch: old),
                    .stop(epoch: old),
                    .cancelScheduler(epoch: old),
                    .armScheduler(seconds: remaining, epoch: epoch),
                    .cancelNotification(epoch: old),
                    .scheduleNotification(seconds: remaining, epoch: epoch),
                ]
            )
        }
    }

    // MARK: - Sleep / wake (reconciliation)

    private static func didWake(_ state: AwakeState, _ ctx: PlanContext) -> Plan {
        guard case .awakeUntil(let deadline, _, let old) = state else {
            return Plan(nextState: state, effects: [])
        }
        let remaining = deadline.secondsRemaining(since: ctx.now)
        if remaining <= 0 {
            return Plan(
                nextState: .idle,
                effects: [
                    .clearTerminationHandler(epoch: old),
                    .stop(epoch: old),
                    .cancelScheduler(epoch: old),
                    .cancelNotification(epoch: old),
                    .fireEnded(epoch: old),
                ]
            )
        }
        let epoch = newEpoch(state, ctx)
        let display = ctx.wallNow.addingTimeInterval(TimeInterval(remaining))
        let argv = caffeinateArguments(flags: ctx.flags, seconds: remaining, pid: ctx.pid)
        return Plan(
            nextState: .awakeUntil(deadline: deadline, displayDeadline: display, epoch: epoch),
            effects: [
                .spawn(argv: argv, epoch: epoch),
                .clearTerminationHandler(epoch: old),
                .stop(epoch: old),
                .cancelScheduler(epoch: old),
                .armScheduler(seconds: remaining, epoch: epoch),
                .cancelNotification(epoch: old),
                .scheduleNotification(seconds: remaining, epoch: epoch),
            ]
        )
    }

    // MARK: - Helpers

    /// The next session id: one past whichever is higher of the id this state
    /// carries and the highest ever issued. Both terms matter — the state's id
    /// keeps a running session's numbering dense, and `lastEpoch` keeps numbering
    /// monotonic across the idle gaps where the state carries none.
    private static func newEpoch(_ state: AwakeState, _ ctx: PlanContext) -> UInt64 {
        max(ctx.lastEpoch, state.epoch ?? 0) + 1
    }

    private static func timedState(seconds: Int, epoch: UInt64, ctx: PlanContext) -> AwakeState {
        let deadline = ctx.now.adding(seconds: seconds)
        let display = ctx.wallNow.addingTimeInterval(TimeInterval(seconds))
        return .awakeUntil(deadline: deadline, displayDeadline: display, epoch: epoch)
    }
}
