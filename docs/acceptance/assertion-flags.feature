# Maps to: Tests/CaffeinateArgumentsTests.swift
# Logic under test: Sources/CaffeinateArguments.swift (pure argv builder + AssertionFlags)
# Related ADR: ../adr/0003-assertion-flag-defaults.md ; RFC: ../rfcs/0001-nodoze.md (AC-1, AC-2, AC-8)

Feature: Choose how aggressively to stay awake
  As a NoDoze user
  I want to control which power assertions caffeinate holds
  So that I can keep the screen on, allow the display to sleep, or stay awake with the lid closed on AC power — without ever leaking an assertion after NoDoze dies

  Background:
    Given NoDoze is installed and running as a menu-bar agent
    And the live process identifier is 4242
    And caffeinate arguments are produced by the pure builder caffeinateArguments(flags:seconds:pid:)

  # --- Default assertion set: screen-on (-d -i) ---

  Scenario: Default flags keep the display on and the system awake
    Given the assertion flags are the default ".fullyAwake"
    When the builder runs for a 30-minute timed session
    Then the argv is exactly ['-d', '-i', '-t', '1800', '-w', '4242']
    And "-d" precedes "-i" in the assertion-flag prefix

  Scenario: Default flags for an indefinite session omit the timeout
    Given the assertion flags are the default ".fullyAwake"
    And the session is indefinite, so seconds is nil
    When the builder runs
    Then the argv is exactly ['-d', '-i', '-w', '4242']
    And the argv does not contain "-t"

  # --- Allow display sleep: drop -d, keep -i only ---

  Scenario: Allowing display sleep drops -d and keeps only -i
    Given the assertion flags are ".allowDisplaySleep"
    When the builder runs for a 10-minute timed session
    Then the argv is exactly ['-i', '-t', '600', '-w', '4242']
    And the argv does not contain "-d"

  Scenario: Allowing display sleep for an indefinite session keeps only -i and omits the timeout
    Given the assertion flags are ".allowDisplaySleep"
    And the session is indefinite, so seconds is nil
    When the builder runs
    Then the argv is exactly ['-i', '-w', '4242']
    And the argv does not contain "-d"
    And the argv does not contain "-t"

  # --- Keep awake with lid closed (AC-only): add -s ---

  Scenario: The AC-only lid-closed toggle adds -s on top of the default screen-on flags
    Given the assertion flags are ".fullyAwake" with the AC-only lid-closed toggle enabled
    When the builder runs for a 30-minute timed session
    Then the argv contains "-s"
    And the argv is exactly ['-d', '-i', '-s', '-t', '1800', '-w', '4242']

  Scenario: The AC-only lid-closed toggle composes with allow-display-sleep
    Given the assertion flags are ".allowDisplaySleep" with the AC-only lid-closed toggle enabled
    When the builder runs for a 10-minute timed session
    Then the argv is exactly ['-i', '-s', '-t', '600', '-w', '4242']
    And the argv does not contain "-d"

  Scenario: The AC-only lid-closed toggle is never part of the default set
    Given the assertion flags are the default ".fullyAwake"
    When the builder runs for a 30-minute timed session
    Then the argv does not contain "-s"

  # --- Timeout placement (-t) only when bounded ---

  Scenario Outline: A bounded session emits -t with the integer remaining seconds
    Given the assertion flags are the default ".fullyAwake"
    When the builder runs for a session of <seconds> seconds
    Then the argv contains "-t" immediately followed by "<seconds>"
    And "-t" appears after the assertion flags and before "-w"

    Examples:
      | seconds |
      | 300     |
      | 600     |
      | 900     |
      | 1800    |
      | 3600    |
      | 7200    |
      | 14400   |

  Scenario: An indefinite session omits -t entirely
    Given the assertion flags are the default ".fullyAwake"
    And the session is indefinite, so seconds is nil
    When the builder runs
    Then the argv does not contain "-t"

  # --- Crash-safety: argv always ends -w <pid> (read live) ---

  Scenario: Every argv ends with -w followed by the live process identifier
    Given the assertion flags are the default ".fullyAwake"
    When the builder runs for a 30-minute timed session
    Then the last two argv elements are "-w" and "4242"

  Scenario: Even an indefinite session ends with -w and the live process identifier
    Given the assertion flags are the default ".fullyAwake"
    And the session is indefinite, so seconds is nil
    When the builder runs
    Then the last two argv elements are "-w" and "4242"

  Scenario: The watched pid is the live pid supplied at spawn, never a cached value
    Given the live process identifier is 7777
    And the assertion flags are the default ".fullyAwake"
    When the builder runs for a 5-minute timed session
    Then the argv is exactly ['-d', '-i', '-t', '300', '-w', '7777']

  # --- Canonical flag ordering: assertion flags, then -t, then -w ---

  Scenario Outline: Each flag permutation maps to the exact argv
    Given the assertion flags are "<flags>"
    And the session duration in seconds is <seconds>
    And the live process identifier is 4242
    When the builder runs
    Then the argv is exactly <argv>

    Examples:
      | flags                       | seconds | argv                                          |
      | .fullyAwake                 | 1800    | ['-d', '-i', '-t', '1800', '-w', '4242']      |
      | .fullyAwake                 | nil     | ['-d', '-i', '-w', '4242']                    |
      | .allowDisplaySleep          | 600     | ['-i', '-t', '600', '-w', '4242']             |
      | .allowDisplaySleep          | nil     | ['-i', '-w', '4242']                          |
      | .fullyAwake + clamshellAC   | 1800    | ['-d', '-i', '-s', '-t', '1800', '-w', '4242']|
      | .fullyAwake + clamshellAC   | nil     | ['-d', '-i', '-s', '-w', '4242']              |
      | .allowDisplaySleep + clamshellAC | 600 | ['-i', '-s', '-t', '600', '-w', '4242']       |
      | .allowDisplaySleep + clamshellAC | nil  | ['-i', '-s', '-w', '4242']                    |

  # --- Changing the flags mid-session (TransitionPlannerTests, SessionCoordinatorTests) ---
  # caffeinate fixes its assertions at spawn, so adopting a settings change means
  # re-spawning. Before this, a mid-session toggle silently did nothing.

  Scenario: Turning on "allow the display to sleep" during a session takes effect at once
    Given an active session spawned with "-d -i"
    When the user allows the display to sleep
    Then a new caffeinate is spawned with "-i" and confirmed before the old one is stopped
    And there is no moment with zero assertions held

  Scenario: Changing the flags does not disturb the countdown
    Given a timed session with 1200 s remaining
    When the user changes any assertion-flag setting
    Then the new spawn carries "-t 1200"
    And the deadline is unchanged — only the argv differs

  Scenario: Changing the flags while idle does nothing
    Given no session is running
    When the user changes an assertion-flag setting
    Then no caffeinate is spawned
    And the setting simply applies to the next session
