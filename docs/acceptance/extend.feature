# Maps to: Tests/TransitionPlannerTests.swift and Tests/SessionControllerTests.swift
# Cross-references: RFC 0001 §5.4, §6.1 F6, §7 AC-5 (../rfcs/0001-nodoze.md)
#                   ADR 0012 (transition planner effect plan), ADR 0013 (spawn-before-kill handoff)
Feature: Add time to a running timed session
  As a NoDoze user who is keeping the Mac awake for a fixed duration
  I want to add more time to a running timed session with one tap
  So that I can extend the awake window without a zero-assertion gap or a drifting countdown

  Background:
    Given NoDoze is installed and running as a menu-bar agent
    And PIDProviding reports the live process id 4242
    And every spawn argv ends with "-w 4242" as the crash-safety backstop
    And the default assertion flags are "-d -i"
    And rapid extends are debounced (coalesced within 250 ms)

  # --- Core extend: spawn-before-kill on a timed session (TransitionPlannerTests, SessionControllerTests) ---

  Scenario: Extend by 5 minutes on a session with 500 s remaining produces a spawn-before-kill handoff
    Given the state is "awakeUntil" with deadline d, epoch e, and 500 s of monotonic-remaining at now
    When the planner evaluates extend(by: 300) at now
    Then it computes the new remaining as (d - now) + 300 = 800 s
    And it emits exactly the ordered effects:
      | order | effect                              |
      | 1     | spawnNew(argv ['-d','-i','-t','800','-w','4242'], epoch e+1) |
      | 2     | confirmStart                        |
      | 3     | stopOld(epoch e)                    |
      | 4     | reArmScheduler(800, epoch e+1)      |
      | 5     | cancelNotification(epoch e)         |
      | 6     | scheduleNotification(800, epoch e+1)|
    And the new state is "awakeUntil" with deadline d+300 and epoch e+1

  Scenario: The new engine is confirmed alive before the old one is stopped
    Given the state is "awakeUntil" with epoch e and 500 s remaining
    When the user extends by 300 s
    Then SessionController spawns the new caffeinate child for epoch e+1
    And it waits for confirmStart to report the new child is live before issuing stopOld
    And stopOld(epoch e) nil's the old terminationHandler before sending SIGTERM
    And at no point are zero power assertions held (no zero-assertion window)
    And exactly one owned caffeinate child remains after the handoff

  Scenario: Extend re-arms the countdown scheduler to the new remaining
    Given the state is "awakeUntil" with epoch e and 500 s remaining
    When the user extends by 300 s
    Then the previous scheduler for epoch e is replaced
    And a fresh scheduler is armed for 800 s under epoch e+1
    And a stale schedulerExpired(epoch e) callback arriving afterward is ignored

  Scenario: Extend cancels the old expiry notification and reschedules a new one
    Given the state is "awakeUntil" with epoch e and 500 s remaining
    And an expiry notification was scheduled under epoch e
    When the user extends by 300 s
    Then the notification for epoch e is cancelled
    And a new expiry notification is scheduled for 800 s under epoch e+1
    And the expiry notification still fires exactly once for the session

  # --- Extend shares the 24-hour session ceiling (TransitionPlannerTests) ---

  Scenario: Extending cannot push a session past the 24-hour ceiling
    Given the state is "awakeUntil" with 86340 s (24 h less a minute) of monotonic-remaining at now
    When the user extends by 3600 s
    Then the new remaining is computed through Duration.add, not raw addition
    And the result saturates at Duration.maxSeconds (86400) rather than reaching 89940
    And the spawn argv carries "-t 86400"
    And the scheduler and expiry notification are armed for 86400 s

  Scenario: Repeated extends saturate rather than accumulating without bound
    Given the state is "awakeUntil" with Duration.maxSeconds of monotonic-remaining
    When the user extends by Duration.maxSeconds three times in a row
    Then the remaining after each extend is still exactly Duration.maxSeconds
    And no `-t` value larger than the documented ceiling ever reaches caffeinate

  Scenario: Extending a session whose deadline has already passed grants only the extension
    Given the state is "awakeUntil" whose deadline is 900 s in the past at now
    When the user extends by 300 s
    Then monotonic-remaining reads as 0, never negative
    And the new remaining is exactly 300 s

  # --- Extend on an indefinite session is a no-op (TransitionPlannerTests, SessionControllerTests) ---

  Scenario: Extend on an indefinite session leaves the engine untouched
    Given the state is "awakeIndefinite" with epoch e
    When the planner evaluates extend(by: 300)
    Then it emits no effects (an empty effect list)
    And no spawnNew effect is emitted
    And no stop effect is emitted
    And the state remains "awakeIndefinite" with epoch e
    And the running caffeinate child and its terminationHandler are unchanged

  # --- Clamp no-ops at the SessionController boundary (TransitionPlannerTests, SessionControllerTests) ---

  Scenario: Extend by zero on a timed session is a clamped no-op
    Given the state is "awakeUntil" with deadline d and epoch e
    When the planner evaluates extend(by: 0) at now
    Then Duration.clamp(0) is nil
    And it emits no effects (an empty effect list)
    And the state remains "awakeUntil" with deadline d and epoch e
    And no new caffeinate child is spawned and no notification is rescheduled

  Scenario: Extend by a negative amount on a timed session is a clamped no-op
    Given the state is "awakeUntil" with deadline d and epoch e
    When the planner evaluates extend(by: -120) at now
    Then Duration.clamp(-120) is nil
    And it emits no effects (an empty effect list)
    And the state remains "awakeUntil" with deadline d and epoch e
    And the running engine, scheduler, and notification are all untouched
