# Maps to: Tests/TransitionPlannerTests.swift and Tests/SessionControllerTests.swift
# Cross-reference: RFC 0001 (../rfcs/0001-nodoze.md) AC-6, AC-7, AC-14;
#   ADR 0012 (../adr/0012-transition-planner-effect-plan.md) pure planner / epoch dedup,
#   ADR 0013 (../adr/0013-spawn-before-kill-handoff.md) start confirmation,
#   ADR 0002 (../adr/0002-monotonic-authoritative-timing.md) sleep/wake reconciliation.
Feature: End exactly once when the timer elapses
  As a NoDoze user who started a timed keep-awake session
  I want the session to end exactly once when its timer elapses, with a single expiry notification
  So that I am never double-notified, never left awake by a missed end, and never notified after I stop early

  Background:
    Given NoDoze is installed and running as a menu-bar agent
    And the process identifier is 4242
    And the current monotonic instant is T0

  # ----------------------------------------------------------------------------
  # TransitionPlannerTests — pure plan(state, event, nowMono) -> [Effect]
  # ----------------------------------------------------------------------------

  Scenario: A timed activation arms both the expiry scheduler and the expiry notification
    Given the session is idle
    When I evaluate plan(idle, activate(.timed 1800), T0)
    Then the ordered effects are [spawn(['-d','-i','-t','1800','-w','4242'], epoch e), armScheduler(1800, e), scheduleNotification(1800, e)]
    And the spawned argv ends with '-w' '4242'
    And exactly one notification is scheduled under epoch e

  Scenario: The scheduler firing for the current epoch ends the session once and fires the end-of-session
    Given the session is awakeUntil(deadline d, epoch e)
    When I evaluate plan(awakeUntil(d, e), schedulerExpired(e), T0)
    Then the ordered effects are [nilHandler(e), stop(e), fireEnded(e)]
    And the next state is idle
    And fireEnded is emitted exactly once

  Scenario: The engine terminating for the current epoch ends the session once and fires the end-of-session
    Given the session is awakeUntil(deadline d, epoch e)
    When I evaluate plan(awakeUntil(d, e), engineTerminated(e), T0)
    Then the ordered effects are [cancelScheduler(e), syncIdle, fireEnded(e)]
    And the next state is idle
    And fireEnded is emitted exactly once

  Scenario: schedulerExpired then engineTerminated for the same epoch fire end-of-session exactly once
    Given the session is awakeUntil(deadline d, epoch e)
    When schedulerExpired(e) is evaluated and moves the session to idle
    And engineTerminated(e) is then evaluated against the now-idle session
    Then the first event emits [nilHandler(e), stop(e), fireEnded(e)]
    And the second event emits [] because epoch e is no longer current
    And fireEnded is emitted exactly once across both events

  Scenario: A stale-epoch engine termination is ignored
    Given the session is awakeUntil(deadline d, epoch e)
    When I evaluate plan(awakeUntil(d, e), engineTerminated(e-1), T0)
    Then the ordered effects are []
    And the next state is awakeUntil(deadline d, epoch e)
    And no fireEnded is emitted

  Scenario: A stale-epoch scheduler expiry is ignored
    Given the session is awakeUntil(deadline d, epoch e)
    When I evaluate plan(awakeUntil(d, e), schedulerExpired(e-1), T0)
    Then the ordered effects are []
    And the next state is awakeUntil(deadline d, epoch e)
    And no fireEnded is emitted

  Scenario: Any expiry callback against an idle session is ignored
    Given the session is idle
    When I evaluate plan(idle, schedulerExpired(any), T0)
    And I evaluate plan(idle, engineTerminated(any), T0)
    Then both evaluations emit []
    And the next state remains idle
    And no fireEnded is emitted

  Scenario: An engine that fails to start cancels the notification and never shows awake
    Given a timed activation for 1800 seconds produced epoch e
    When I evaluate plan(awakeUntil(d, e), engineFailedToStart(e), T0)
    Then the ordered effects are [cancelScheduler(e), cancelNotification(e), surfaceError]
    And the next state is idle
    And no fireEnded is emitted

  Scenario: Extending an active session cancels the old notification and schedules a fresh one
    Given the session is awakeUntil(deadline d, epoch e) with 500 seconds remaining at T0
    When I evaluate plan(awakeUntil(d, e), extend(by: 300), T0)
    Then the ordered effects are [spawnNew(['-d','-i','-t','800','-w','4242'], epoch e+1), confirmStart, stopOld(e), reArmScheduler(800, e+1), cancelNotification(e), scheduleNotification(800, e+1)]
    And exactly one notification is scheduled under epoch e+1

  Scenario: A zero-or-negative extend is clamped to a no-op and reschedules nothing
    Given the session is awakeUntil(deadline d, epoch e)
    When I evaluate plan(awakeUntil(d, e), extend(by: 0), T0)
    Then the ordered effects are []
    And the existing notification for epoch e is left untouched

  Scenario: On wake with time still remaining, the notification is rescheduled to the corrected remaining
    Given the session is awakeUntil(deadline d, epoch e) with 200 seconds monotonic-remaining
    When I evaluate plan(awakeUntil(d, e), didWake(), T0)
    Then the ordered effects are [spawnNew(['-d','-i','-t','200','-w','4242'], epoch e+1), confirmStart, stopOld(e), reArmScheduler(200, e+1)]
    And the next state is awakeUntil with epoch e+1

  Scenario: On wake after the timer elapsed during sleep, the session ends exactly once
    Given the session is awakeUntil(deadline d, epoch e) with 0 seconds monotonic-remaining
    When I evaluate plan(awakeUntil(d, e), didWake(), T0)
    Then the ordered effects are [nilHandler(e), stop(e), fireEnded(e)]
    And the next state is idle
    And fireEnded is emitted exactly once

  # ----------------------------------------------------------------------------
  # SessionControllerTests — applying effects through fake ports
  # ----------------------------------------------------------------------------

  Scenario: Deactivating early cancels the pending expiry notification
    Given an active awakeUntil session for epoch e with a scheduled notification
    When I call deactivate()
    Then the engine terminationHandler is nil'd before SIGTERM
    And the countdown scheduler is cancelled
    And the pending notification for epoch e is cancelled
    And the next state is idle

  Scenario: A deliberate stop never produces a spurious end-of-session from the engine
    Given an active awakeUntil session for epoch e
    When I call deactivate() and the engine's terminationHandler has been nil'd
    Then the deliberate SIGTERM does not deliver engineTerminated(e)
    And fireEnded is emitted at most once

  Scenario: The expiry notification fires once on natural expiry
    Given an active awakeUntil session for epoch e with a scheduled notification
    When the fake scheduler fires schedulerExpired(e)
    Then the fake notifier records exactly one fire for epoch e
    And the notifier records no cancellation for epoch e
    And the next state is idle

  Scenario: The expiry notification is cancelled when the session is stopped before it elapses
    Given an active awakeUntil session for epoch e with a scheduled notification
    When I call deactivate() before schedulerExpired(e) is delivered
    Then the fake notifier records exactly one cancellation for epoch e
    And the fake notifier records no fire for epoch e
    And the next state is idle

  Scenario: Low-battery auto-off cancels the pending notification and notifies auto-off
    Given an active awakeUntil session for epoch e with a scheduled notification
    When lowPower(snapshot) arrives and BatteryPolicy.shouldAutoOff is true
    Then the engine terminationHandler is nil'd before stop
    And the countdown scheduler is cancelled
    And the pending expiry notification for epoch e is cancelled
    And an auto-off notification is delivered
    And the next state is idle
