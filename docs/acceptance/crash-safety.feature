# Maps to: Tests/TransitionPlannerTests.swift and Tests/CaffeinateArgumentsTests.swift
# (with supporting assertions in Tests/SessionControllerTests.swift)
# Source of truth: docs/rfcs/0001-nodoze.md (AC-3, AC-5, AC-6, AC-8) and
#                  docs/research/hardened-design.md (BDD section, §2 guarantees).

Feature: Never leave the Mac awake after NoDoze dies
  As a NoDoze user
  I want every caffeinate child to be bound to NoDoze's own live process and the UI to only
    ever claim "awake" when an assertion is genuinely held
  So that a crash, force-quit, failed spawn, or rapid re-activation can never strand a power
    assertion that keeps my Mac awake forever

  Background:
    Given NoDoze is installed and running as a menu-bar agent
    And NoDoze's live process identifier is 4242

  # --- Crash-safety by construction: every spawn argv ends with -w <live PID> ---

  Scenario: Timed activation binds the assertion to NoDoze's live PID
    Given NoDoze is idle
    When the transition planner plans activate(.timed(1800)) at the current monotonic instant
    Then the plan spawns caffeinate with argv ['-d', '-i', '-t', '1800', '-w', '4242']
    And the argv ends with '-w' followed by the live PID 4242
    And a countdown scheduler is armed for 1800 seconds
    And an expiry notification is scheduled for 1800 seconds

  Scenario: Indefinite activation still binds the assertion to NoDoze's live PID
    Given NoDoze is idle
    When the transition planner plans activate(.indefinite) at the current monotonic instant
    Then the plan spawns caffeinate with argv ['-d', '-i', '-w', '4242']
    And the argv contains no '-t' flag
    And the argv ends with '-w' followed by the live PID 4242
    And no countdown scheduler is armed

  Scenario: Allow-display-sleep drops -d but still ends with -w <live PID>
    Given NoDoze is idle
    And the assertion flags are set to allow display sleep
    When the transition planner plans activate(.timed(600))
    Then the plan spawns caffeinate with argv ['-i', '-t', '600', '-w', '4242']
    And the argv ends with '-w' followed by the live PID 4242

  Scenario: Clamshell-AC adds -s but still ends with -w <live PID>
    Given NoDoze is idle
    And the assertion flags are set to keep awake with the lid closed on AC power
    When the transition planner plans activate(.timed(600))
    Then the spawned argv contains '-s'
    And the argv ends with '-w' followed by the live PID 4242

  Scenario: The watched PID is read live at spawn, never cached
    Given NoDoze is idle
    When any spawn effect is planned
    Then the '-w' argument is ProcessInfo.processInfo.processIdentifier read at spawn time
    And it is never a value cached from an earlier session

  Scenario: On app death the kernel auto-releases the assertion (documented empirical behavior)
    Given a caffeinate child is running with '-w 4242'
    When the NoDoze process at PID 4242 dies by crash or force-quit
    Then the kernel auto-releases the power assertion within roughly 1 to 2 seconds after PID 4242 exits
    And the Mac is no longer kept awake by the orphaned child

  Scenario: Without -w caffeinate would assert forever (the failure mode -w prevents)
    Given a hypothetical caffeinate child spawned without a '-w' argument
    When the NoDoze process dies
    Then that child would reparent to launchd at PPID 1
    And it would keep asserting forever until the next reboot
    And NoDoze never spawns caffeinate without a trailing '-w <live PID>' precisely to prevent this

  # --- Start confirmation: never show "awake" without a confirmed live assertion (AC-3) ---

  Scenario: An engine that exits immediately at spawn never produces an awake state
    Given NoDoze is idle
    And the engine will exit immediately at spawn so start is not confirmed
    When the user attempts to activate a timed session
    Then NoDoze remains idle
    And the menu-bar glyph stays cup.and.saucer
    And an error is surfaced to the user

  Scenario: engineFailedToStart from a timed session tears down without ever showing awake
    Given NoDoze is in awakeUntil with epoch e immediately after a spawn
    When the transition planner receives engineFailedToStart(e)
    Then the plan cancels the scheduler for epoch e
    And the plan cancels the notification for epoch e
    And the plan surfaces an error
    And NoDoze returns to idle without the glyph ever changing to cup.and.saucer.fill

  # --- Spawn-before-kill handoff: never a zero-assertion window (AC-5) ---

  Scenario: Extending a timed session spawns and confirms the new child before killing the old
    Given NoDoze is in awakeUntil with epoch e and 500 seconds remaining
    When the user extends the session by 300 seconds
    Then the transition planner emits effects in order:
      | spawnNew(['-d','-i','-t','800','-w','4242'], e+1) |
      | confirmStart                                      |
      | stopOld(e)                                        |
      | reArmScheduler(800, e+1)                          |
      | cancelNotification(e)                             |
      | scheduleNotification(800, e+1)                    |
    And the old child is only stopped after the new child is confirmed alive
    And there is never a moment with zero assertions held

  Scenario: Re-activating while active hands off to exactly one owned child
    Given NoDoze is active with epoch e
    When the user re-activates a new duration
    Then the new caffeinate is spawned and confirmed alive before the old one is SIGTERM'd
    And at most one owned caffeinate child remains after the handoff

  Scenario: Extend on an indefinite session is a no-op that leaves the running engine untouched
    Given NoDoze is in awakeIndefinite with epoch e
    When the user invokes extend
    Then the transition planner emits no effects
    And no new caffeinate is spawned
    And the running engine is not stopped

  # --- Epoch de-duplication: end the session exactly once, never strand a child (AC-6) ---

  Scenario: Scheduler expiry then engine termination for the same epoch ends the session once
    Given NoDoze is in awakeUntil with epoch e
    When schedulerExpired(e) arrives and then engineTerminated(e) arrives for the same epoch
    Then end-of-session fires exactly once
    And the second event is treated as a stale-epoch no-op
    And NoDoze ends in idle with no orphaned child

  Scenario: A stale-epoch engine termination is ignored
    Given NoDoze is in awakeUntil with current epoch e
    When the transition planner receives engineTerminated(e-1)
    Then the plan emits no effects
    And the current session is left running

  Scenario: A stale-epoch scheduler expiry while idle is ignored
    Given NoDoze is idle
    When schedulerExpired for any past epoch arrives
    Then the plan emits no effects
    And NoDoze stays idle

  Scenario: Deliberate stop nils the termination handler before SIGTERM
    Given NoDoze is active with epoch e
    When the user deactivates the session
    Then the engine termination handler for epoch e is nil'd before the engine is stopped
    And the deliberate SIGTERM does not produce a spurious engineTerminated event
    And NoDoze returns to idle

  Scenario: An external kill of the engine is authoritative and collapses to idle
    Given NoDoze is in awakeIndefinite with epoch e
    When engineTerminated(e) arrives from an external kill
    Then NoDoze syncs to idle
    And the menu-bar glyph returns to cup.and.saucer

  # --- Clamp no-ops: a zero or negative duration never spawns an assertion (AC-1) ---

  Scenario: Activating a zero-second timed session spawns nothing
    Given NoDoze is idle
    When the transition planner plans activate(.timed(0))
    Then the plan emits no effects
    And NoDoze stays idle
    And no caffeinate is spawned
    And no notification is scheduled

  Scenario: Extending an active session by zero seconds is a no-op
    Given NoDoze is in awakeUntil with epoch e
    When the user extends the session by 0 seconds
    Then the plan emits no effects
    And the running engine is untouched

  # --- Sleep/wake reconciliation: never keep the Mac awake past a deadline crossed during sleep ---

  Scenario: Waking with time left respawns caffeinate with the corrected -t and re-arms
    Given NoDoze is in awakeUntil with epoch e and 200 seconds of monotonic remaining
    When didWake() arrives
    Then the plan spawns a new caffeinate with '-t 200', confirms it, stops the old child for epoch e, and re-arms the scheduler for 200 seconds at epoch e+1
    And there is never a zero-assertion window during the respawn

  Scenario: Waking after the deadline was crossed during sleep ends the session once
    Given NoDoze is in awakeUntil with epoch e whose monotonic remaining reached 0 during sleep
    When didWake() arrives
    Then the plan nils the handler for epoch e, stops the engine, and fires end-of-session once
    And NoDoze returns to idle
    And the Mac is no longer kept awake

  Scenario: Quitting cleans up the current child before terminating
    Given NoDoze is active with current epoch e
    When the user quits NoDoze
    Then the plan nils the handler for epoch e and stops the engine before the app terminates
    And if NoDoze instead crashes before this runs, the trailing '-w 4242' is the backstop that releases the assertion

  # --- Verified against the real binary (scripts/integration-test.sh) ---------
  # Every other scenario in this repo is checked against a fake engine, which can
  # only prove that NoDoze *intends* the right argv. These run /usr/bin/caffeinate
  # and read real assertions out of `pmset -g assertions`, scoped to the pid we
  # spawned so other processes on the machine cannot affect the result.

  Scenario: The default argv really holds both power assertions
    Given a caffeinate spawned with "-d -i -t 60 -w <watched pid>"
    When the system's assertions are read for that caffeinate's pid
    Then it holds PreventUserIdleDisplaySleep, from "-d"
    And it holds PreventUserIdleSystemSleep, from "-i"

  Scenario: A force-quit of NoDoze cannot orphan an assertion
    Given a caffeinate watching a live process with "-w <watched pid>"
    When the watched process is SIGKILLed, as in a crash or a force-quit
    Then caffeinate exits on its own within 5 seconds
    And no assertion remains attributed to it
    And no reboot is needed to release it

  Scenario: Dropping "-d" really lets the display sleep
    Given a caffeinate spawned with "-i -t 60 -w <watched pid>"
    When the system's assertions are read for that caffeinate's pid
    Then it holds PreventUserIdleSystemSleep
    And it does NOT hold PreventUserIdleDisplaySleep

  Scenario: A "-t" timeout really releases without intervention
    Given a caffeinate spawned with "-d -i -t 2 -w <watched pid>"
    When more than 2 seconds elapse
    Then caffeinate exits on its own
    And the assertion it held is released
