// SessionCoordinator.swift
// The intent layer: everything that decides WHEN and IN WHAT ORDER to touch the
// SessionController, and how automatic triggers interact with manual control.
// In coverage. Imports only Foundation.
//
// This used to live in AppViewModel, on the excluded side of the coverage boundary,
// which was wrong: the ordering rules here are exactly the kind of decision the
// project lifts into pure, covered code (ADR 0012, ADR 0016). Two of them are
// genuinely subtle and neither is obvious from reading a call site:
//
//   - Trigger bookkeeping must be settled BEFORE the controller ends a session.
//     Ending a session synchronously re-evaluates triggers, so a manual stop that
//     recorded its suppression afterward would be undone by its own side effect.
//   - A session that ends on its own hands back to a still-standing trigger, but a
//     low-battery auto-off must NOT — which holds because `.fireEnded` is planned
//     for expiry and engine death, and never for auto-off.
//
// The view model above this is now a mirror: it forwards intents and republishes
// state, with no ordering knowledge of its own.

import Foundation

/// What the coordinator observes about the world outside the session itself.
struct TriggerInputs: Equatable {
    var runningApps: Set<String> = []
    var externalDisplayConnected = false
}

final class SessionCoordinator {
    /// How long rapid extends are coalesced before one handoff is performed
    /// (RFC 0001 §6.1 F6). Each extend is a spawn-before-kill handoff, so tapping
    /// "+15m" five times would otherwise churn five caffeinate children.
    static let extendDebounceMilliseconds = 250

    private let controller: SessionController
    private let settings: Settings
    private let scheduler: Scheduler
    private let triggers: TriggerCoordinator
    private var inputs = TriggerInputs()
    private var currentDemand = false
    private var pendingExtendSeconds = 0
    private var extendDebounce: Cancellable?

    /// Fired when a spawn fails start-confirmation (ADR 0013) so the UI can say so.
    var onStartFailure: () -> Void = {}
    /// Fired on every genuine session transition.
    var onStateChange: (AwakeState) -> Void = { _ in }
    /// Fired with the seconds remaining, roughly once a second while timed.
    var onRemaining: (Int) -> Void = { _ in }

    init(
        controller: SessionController,
        settings: Settings,
        scheduler: Scheduler,
        triggers: TriggerCoordinator = TriggerCoordinator()
    ) {
        self.controller = controller
        self.settings = settings
        self.scheduler = scheduler
        self.triggers = triggers

        controller.onStateChange = { [unowned self] state in self.onStateChange(state) }
        controller.onRemaining = { [unowned self] seconds in self.onRemaining(seconds) }
        controller.onError = { [unowned self] in self.onStartFailure() }
        controller.onSessionEnded = { [unowned self] _ in self.sessionEndedOnItsOwn() }
    }

    /// The controller's own state — authoritative, unlike a published mirror that
    /// updates a beat later.
    var state: AwakeState { controller.state }
    var isActive: Bool { controller.state.isActive }
    /// Whether an automatic trigger currently demands that the Mac stay awake.
    var hasTriggerDemand: Bool { currentDemand }

    // MARK: - Manual intents

    func toggle() {
        if isActive {
            stop()
        } else {
            activate(.indefinite)
        }
    }

    func activate(_ mode: AwakeMode) {
        recordManualActivation(mode)
        controller.handle(.activate(mode))
    }

    /// Activate a duration expressed in minutes. Returns the clamped seconds, or
    /// `nil` if the value was rejected by the shared `Duration` boundary.
    @discardableResult
    func activateMinutes(_ minutes: Int) -> Int? {
        guard let seconds = Duration.minutesToSeconds(minutes) else {
            return nil
        }
        activate(.timed(seconds: seconds))
        return seconds
    }

    /// Add time, coalescing taps inside the debounce window into one handoff.
    /// The accumulation is overflow-safe and the total still goes through the
    /// planner's own clamp, so coalescing cannot smuggle past the 24-hour ceiling.
    func extend(minutes: Int) {
        guard let seconds = Duration.minutesToSeconds(minutes) else {
            return
        }
        pendingExtendSeconds = Duration.add(pendingExtendSeconds, seconds)
        extendDebounce?.cancel()
        extendDebounce = scheduler.schedule(afterMilliseconds: Self.extendDebounceMilliseconds) { [unowned self] in
            self.flushPendingExtend()
        }
    }

    /// Apply whatever the debounce window accumulated.
    private func flushPendingExtend() {
        extendDebounce = nil
        let seconds = pendingExtendSeconds
        pendingExtendSeconds = 0
        if seconds > 0 {
            controller.handle(.extend(seconds: seconds))
        }
    }

    /// Stop deliberately. The suppression is recorded first: `.deactivate` ends the
    /// session, which re-evaluates triggers, which would otherwise re-activate what
    /// the user just turned off while the demand still stands.
    func stop() {
        triggers.manualDeactivated(demand: currentDemand)
        controller.handle(.deactivate)
    }

    func quit() {
        controller.handle(.quit)
    }

    /// Dispatch an already-clamped `nodoze://` route (ADR 0009).
    func apply(route: RouteEffect) {
        switch route {
        case .none:
            return
        case .activateTimed(let seconds):
            activate(.timed(seconds: seconds))
        case .activateIndefinite:
            activate(.indefinite)
        case .stop:
            stop()
        case .toggle:
            toggle()
        case .extend(let seconds):
            // A scripted extend is applied immediately: `nodoze://extend` has no
            // tap-repeat problem, and a caller expects it to have taken effect.
            controller.handle(.extend(seconds: seconds))
        }
    }

    // MARK: - System events

    func systemWillSleep() {
        controller.handle(.willSleep)
    }

    func systemDidWake() {
        controller.handle(.didWake)
    }

    func powerChanged(_ snapshot: BatterySnapshot) {
        controller.handle(.lowPower(snapshot))
    }

    /// The user changed a setting that affects the caffeinate argv. Adopt it now:
    /// flags are fixed at spawn, so before this a mid-session change to "allow the
    /// display to sleep" silently did nothing until the next activation.
    func assertionFlagsChanged() {
        controller.handle(.flagsChanged)
    }

    /// Restore the previous session at launch, if the user asked for that. The
    /// restored session counts as manually held: the user chose it, not a trigger.
    func restoreLastSessionIfEnabled() {
        guard settings.restoreLastSession, let mode = settings.lastSession else {
            return
        }
        activate(mode)
    }

    // MARK: - Automatic triggers

    func runningAppsChanged(_ bundleIDs: Set<String>) {
        inputs.runningApps = bundleIDs
        evaluateTriggers()
    }

    func externalDisplayChanged(_ connected: Bool) {
        inputs.externalDisplayConnected = connected
        evaluateTriggers()
    }

    private func evaluateTriggers() {
        currentDemand = TriggerPolicy.shouldHoldAwake(
            TriggerConditions(
                watchedApps: Set(settings.triggerApps),
                runningApps: inputs.runningApps,
                triggerOnExternalDisplay: settings.triggerOnExternalDisplay,
                externalDisplayConnected: inputs.externalDisplayConnected
            )
        )
        switch triggers.demandChanged(demand: currentDemand, isActive: isActive) {
        case .activate:
            controller.handle(.activate(.indefinite))
        case .deactivate:
            controller.handle(.deactivate)
        case .none:
            return
        }
    }

    /// A session ended without the user asking (expiry, or the child dying). If a
    /// trigger still demands awake, it should get the session it was denied while
    /// the manual one was running. Safe to run synchronously: `SessionController`
    /// delivers this after committing the idle state.
    private func sessionEndedOnItsOwn() {
        evaluateTriggers()
    }

    private func recordManualActivation(_ mode: AwakeMode) {
        triggers.manualActivated()
        settings.lastSession = mode
    }
}
