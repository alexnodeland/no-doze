# Maps to: Tests/SessionControllerTests.swift (and Tests/TransitionPlannerTests.swift)
Feature: Stop a session cleanly
  As a NoDoze user
  I want a running keep-awake session to stop deterministically — whether I stop it, the engine dies on its own, or I quit the app
  So that the Mac returns to normal sleep behaviour, the menu-bar cup empties, and no orphaned caffeinate assertion is ever left holding the system awake

  Background:
    Given NoDoze is installed and running as a menu-bar agent
    And the current process PID is 4242

  # ---------------------------------------------------------------------------
  # Deliberate deactivation (handler nil'd before SIGTERM)
  # SessionControllerTests: deactivate nils handler before stop, cancels
  # scheduler + notification, returns to idle.
  # ---------------------------------------------------------------------------

  Scenario: Deactivate a timed session nils the handler before SIGTERM, cancels scheduler and notification, and returns to idle
    Given the app is in state awakeUntil with epoch e
    And a caffeinate child is running with argv ['-d','-i','-t','1800','-w','4242']
    And a countdown scheduler is armed for epoch e
    And an expiry notification is scheduled for epoch e
    When the user calls deactivate()
    Then the engine's terminationHandler is nil'd before stop(e) is sent
    And the scheduler for epoch e is cancelled
    And the engine is SIGTERM'd via stop(e)
    And the notification for epoch e is cancelled
    And the app returns to idle
    And the menu-bar glyph becomes cup.and.saucer
    And no spurious engineTerminated event is produced for epoch e

  Scenario: Deactivating an indefinite session nils the handler and stops the engine, returning to idle
    Given the app is in state awakeIndefinite with epoch e
    And a caffeinate child is running with argv ['-d','-i','-w','4242']
    When the user calls deactivate()
    Then the planner emits the ordered effects [nilHandler(e), stop(e)]
    And the engine's terminationHandler is nil'd before stop(e) is sent
    And the app returns to idle
    And the menu-bar glyph becomes cup.and.saucer

  Scenario: Toggle while indefinite stops the session and returns to idle
    Given the app is in state awakeIndefinite with epoch e
    When the user calls toggle()
    Then the planner emits the ordered effects [nilHandler(e), stop(e)]
    And the engine's terminationHandler is nil'd before stop(e) is sent
    And the app returns to idle

  Scenario: Toggle while timed stops the session, cancels scheduler and notification, and returns to idle
    Given the app is in state awakeUntil with epoch e
    When the user calls toggle()
    Then the planner emits the ordered effects [nilHandler(e), cancelScheduler(e), stop(e), cancelNotification(e)]
    And the engine's terminationHandler is nil'd before stop(e) is sent
    And the app returns to idle
    And the menu-bar glyph becomes cup.and.saucer

  # ---------------------------------------------------------------------------
  # Unexpected external termination (authoritative; collapses to idle)
  # SessionControllerTests: unexpected external engineTerminated from indefinite
  # collapses to idle and empties the cup.
  # ---------------------------------------------------------------------------

  Scenario: Unexpected external engineTerminated from indefinite collapses to idle and empties the cup
    Given the app is in state awakeIndefinite with epoch e
    And a caffeinate child is running with argv ['-d','-i','-w','4242']
    When the engine is killed externally and engineTerminated(e) fires
    Then the planner emits the effect [syncIdle]
    And the external termination is treated as authoritative
    And the app collapses to idle
    And the menu-bar glyph becomes cup.and.saucer

  Scenario: Unexpected external engineTerminated from a timed session cancels the scheduler and ends the session once
    Given the app is in state awakeUntil with epoch e
    When the engine is killed externally and engineTerminated(e) fires
    Then the planner emits the ordered effects [cancelScheduler(e), syncIdle, fireEnded(e)]
    And the app collapses to idle
    And the menu-bar glyph becomes cup.and.saucer

  # ---------------------------------------------------------------------------
  # End-of-session de-duplication (epoch guard; fires exactly once)
  # ---------------------------------------------------------------------------

  Scenario: Scheduler expiry ends a timed session exactly once
    Given the app is in state awakeUntil with epoch e
    When schedulerExpired(e) fires
    Then the planner emits the ordered effects [nilHandler(e), stop(e), fireEnded(e)]
    And end-of-session fires exactly once
    And the app returns to idle

  Scenario: Scheduler expiry then engine termination for the same epoch fires end-of-session exactly once
    Given the app is in state awakeUntil with epoch e
    When schedulerExpired(e) fires
    And engineTerminated(e) subsequently fires
    Then end-of-session fireEnded fires exactly once
    And the second event is treated as a stale-epoch path and yields no effects
    And the app is idle

  # ---------------------------------------------------------------------------
  # Stale-epoch callbacks are ignored
  # ---------------------------------------------------------------------------

  Scenario: A stale engineTerminated for a previous epoch is ignored
    Given the app is in state awakeUntil with epoch e
    When engineTerminated(e-1) fires
    Then the planner emits no effects
    And the app remains in state awakeUntil with epoch e

  Scenario Outline: Stale callbacks while idle are ignored
    Given the app is in state idle
    When <event> fires for any epoch
    Then the planner emits no effects
    And the app remains idle

    Examples:
      | event                |
      | engineTerminated     |
      | engineFailedToStart  |
      | schedulerExpired     |

  # ---------------------------------------------------------------------------
  # Low-battery auto-off
  # ---------------------------------------------------------------------------

  Scenario: Low-battery auto-off stops an indefinite session and notifies
    Given the app is in state awakeIndefinite with epoch e
    And BatteryPolicy.shouldAutoOff returns true for the battery snapshot
    When lowPower(snapshot) is delivered
    Then the planner emits the ordered effects [nilHandler(e), stop(e), notifyAutoOff]
    And the engine's terminationHandler is nil'd before stop(e) is sent
    And the app returns to idle

  Scenario: Low-battery auto-off stops a timed session, cancels scheduler and notification, and notifies
    Given the app is in state awakeUntil with epoch e
    And BatteryPolicy.shouldAutoOff returns true for the battery snapshot
    When lowPower(snapshot) is delivered
    Then the planner emits the ordered effects [nilHandler(e), cancelScheduler(e), stop(e), cancelNotification(e), notifyAutoOff]
    And the app returns to idle

  # ---------------------------------------------------------------------------
  # Cleanup on quit (crash-safety backstop is -w <pid>)
  # ---------------------------------------------------------------------------

  Scenario: Quitting an active session nils the handler and stops the engine before the app terminates
    Given the app is in state awakeUntil with epoch e
    When the user calls quit()
    Then the planner emits the ordered effects [nilHandler(e), stop(e)]
    And the engine's terminationHandler is nil'd before stop(e) is sent
    And the app returns to idle before NSApp.terminate runs
    And the -w 4242 argument remains the crash-safety backstop if the app dies before cleanup completes
