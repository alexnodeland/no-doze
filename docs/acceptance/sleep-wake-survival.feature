# Maps to: Tests/TransitionPlannerTests.swift (and Tests/SessionControllerTests.swift)
Feature: Stay correct across real system sleep and clock jumps
  As a NoDoze user who lets the Mac sleep (lid close on battery, forced sleep) while a timed session is running
  I want the countdown and the underlying caffeinate assertion to stay correct across real sleep and wall-clock jumps
  So that the menu bar never lies about how long the Mac will be kept awake, and the session ends exactly when it should

  # Design basis:
  #  - Remaining-duration math uses MonoInstant from mach_continuous_time, which advances during system
  #    sleep and is immune to NTP / DST / manual clock changes: remaining = max(0, deadlineMono - nowMono()).
  #  - displayDeadline (a wall-clock Date) exists only to render "until 3:45 PM" and is never used for expiry.
  #  - caffeinate's -t pauses while the process is frozen during sleep, so on .didWake the controller reconciles.
  #  - willSleep() is a no-op because the monotonic clock survives sleep on its own.

  Background:
    Given NoDoze is installed and running as a menu-bar agent
    And the controller reads its own live PID "4242" at every spawn
    And remaining-duration is computed from the monotonic clock "mach_continuous_time", which advances during sleep
    And the wall-clock Date is used for display only and never for any expiry decision

  Scenario: didWake with 200 seconds of monotonic-remaining respawns caffeinate and re-arms
    Given the app is in state "awakeUntil" with epoch "e"
    And the monotonic-remaining is 200 seconds
    When "didWake()" arrives
    Then the planner emits the ordered effects "[spawnNew(-t 200, e+1), confirmStart, stopOld(e), reArmScheduler(200, e+1)]"
    And the new caffeinate is spawned with argv ending in "['-t', '200', '-w', '4242']"
    And the new child's live start is confirmed before the old child is stopped
    And the old child is SIGTERM'd only after the new one is confirmed, so there is no zero-assertion window
    And the countdown scheduler re-arms for 200 seconds under epoch "e+1"
    And the new state is "awakeUntil" with the reconciled deadline and epoch "e+1"

  Scenario: didWake after remaining reached 0 during sleep ends the session exactly once
    Given the app is in state "awakeUntil" with epoch "e"
    And the monotonic-remaining computed as "max(0, deadlineMono - nowMono())" is 0 seconds
    When "didWake()" arrives
    Then the planner emits the ordered effects "[nilHandler(e), stop(e), fireEnded(e)]"
    And the engine's terminationHandler is nil'd before the deliberate stop so no spurious "engineTerminated" fires
    And the expiry notification "fireEnded(e)" is delivered exactly once
    And no new caffeinate child is spawned
    And the new state is "idle"
    And the menu-bar cup returns to the empty glyph "cup.and.saucer"

  Scenario: willSleep is a no-op because the monotonic clock survives sleep
    Given the app is in any active state with epoch "e"
    When "willSleep()" arrives
    Then the planner emits no effects "[]"
    And the running caffeinate child is left untouched
    And the countdown scheduler is left armed under epoch "e"
    And the state is unchanged

  Scenario: didWake on an indefinite session needs no reconciliation
    Given the app is in state "awakeIndefinite" with epoch "e"
    When "didWake()" arrives
    Then the planner emits no effects "[]"
    And the running caffeinate child is left untouched
    And the state stays "awakeIndefinite" with epoch "e"

  Scenario: A wall-clock NTP / DST / manual clock jump does not corrupt the remaining time
    Given the app is in state "awakeUntil" with 200 seconds of monotonic-remaining
    When the system wall-clock Date jumps forward or backward due to NTP, DST, or a manual change
    And the monotonic clock "mach_continuous_time" is unaffected by the jump
    And "tick()" arrives
    Then the published remaining is still derived as "max(0, deadlineMono - nowMono())"
    And the published remaining is unaffected by the wall-clock jump
    And only the display-only "until HH:MM" label may change, with no effect on expiry
    And the state stays "awakeUntil" with the same epoch

  Scenario: SessionController respawns with the corrected -t after the fake clock advances by the sleep delta
    Given the app is in state "awakeUntil" with epoch "e" and a deadline 500 seconds out
    And the Mac sleeps and the FakeClock's monotonic time advances by 300 seconds while the process is frozen
    And the kernel's caffeinate "-t" countdown paused during sleep and is now stale
    When "didWake()" arrives
    Then the controller computes the corrected monotonic-remaining of 200 seconds
    And a new caffeinate is spawned with argv ending in "['-t', '200', '-w', '4242']" under epoch "e+1"
    And the new child's start is confirmed before the stale child is SIGTERM'd
    And the countdown scheduler re-arms for 200 seconds under epoch "e+1"

  Scenario: didWake respawn that fails to start never shows awake
    Given the app is in state "awakeUntil" with epoch "e" and 200 seconds of monotonic-remaining
    When "didWake()" arrives and the respawned engine exits immediately at start
    Then the engine reports "engineFailedToStart(e+1)" because the child was not alive after the grace beat
    And the stale child is not left as the owned engine
    And the scheduler and notification for the failed session are cancelled
    And an error is surfaced and the menu bar never shows "awake"
    And the new state is "idle"

  Scenario: A stale-epoch didWake reconciliation effect is ignored
    Given the app is in state "awakeUntil" with the current epoch "e"
    When a reconciliation callback tagged with a previous epoch "e-1" arrives
    Then the callback is ignored because its epoch does not match the current epoch
    And the planner emits no effects "[]"
    And the running session is left untouched

  Scenario: didWake re-arm is epoch-bumped so the pre-sleep scheduler cannot double-fire
    Given the app is in state "awakeUntil" with epoch "e"
    And the pre-sleep countdown scheduler was armed under epoch "e"
    And the monotonic-remaining is 200 seconds
    When "didWake()" reconciles and re-arms under epoch "e+1"
    And a late "schedulerExpired(e)" from the pre-sleep timer subsequently arrives
    Then the stale "schedulerExpired(e)" is ignored because epoch "e" no longer matches "e+1"
    And the planner emits no effects "[]" for the stale event
    And the session ends exactly once, driven only by the epoch "e+1" timeline
