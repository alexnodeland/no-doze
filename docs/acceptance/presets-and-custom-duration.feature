# Maps to: Tests/SettingsTests.swift and Tests/DurationTests.swift
# Pure logic under test: Sources/Settings.swift (presetMinutes), Sources/Duration.swift
# Related: RFC 0001 (../rfcs/0001-nodoze.md) §6.1 F2/F3/F4, §7 AC-1; ADR 0001/ADR 0012.
#
# v0.3.1 replaced the fixed v1 preset enum with user-configurable quick durations,
# so the scenarios below describe the stored minutes list rather than a fixed set.
Feature: Pick a duration quickly
  As a NoDoze user
  I want to choose one of my own quick durations, a custom duration, or indefinite
  So that I can keep my Mac awake for exactly as long as I intend, with no surprising
  or unsafe durations reaching the caffeinate engine.

  Background:
    Given NoDoze is installed and running as a menu-bar agent
    And the duration logic is exercised through the pure types Settings and Duration

  # ----------------------------------------------------------------------------
  # SettingsTests.swift — the configurable quick-duration list
  # ----------------------------------------------------------------------------

  Scenario: A fresh install offers a sensible set of quick durations
    Given the quick-duration setting has never been written
    When the quick durations are read
    Then the result is exactly 5, 10, 15, 30, 60, 120, and 240 minutes

  Scenario: Saving quick durations drops junk, de-duplicates, and sorts
    Given the user saves the quick durations 30, 5, 5, 105, 60, 0, and -1
    When the quick durations are read back
    Then the result is exactly 5, 30, 60, and 105 minutes
    And no non-positive value survives

  Scenario: The quick-duration list can be emptied deliberately
    Given the user removes every quick duration
    When the quick durations are read back
    Then the result is an empty list
    And the popover invites the user to add some in Settings
    And it does NOT silently fall back to the defaults

  Scenario: A quick-duration list written from outside the app is normalized on read
    Given the stored value is "60,5,5,30,60" (written by `defaults write`, a sync, or an older build)
    When the quick durations are read
    Then the result is exactly 5, 30, and 60 minutes
    And no duplicate reaches the views, whose list identity is the minutes value itself

  Scenario: Unparseable stored entries are dropped rather than failing the read
    Given the stored value is "5,abc,-3,30"
    When the quick durations are read
    Then the result is exactly 5 and 30 minutes

  # ----------------------------------------------------------------------------
  # DurationTests.swift — the one clamp boundary every entry point shares
  # ----------------------------------------------------------------------------

  Scenario: A positive custom duration is accepted
    Given the user enters a custom duration of 25 minutes
    When the custom duration is validated and resolved to seconds
    Then the result is exactly 1500
    And the value is accepted

  Scenario Outline: A non-positive custom duration is rejected
    Given the user enters a custom duration of <minutes> minutes
    When the custom duration is validated
    Then the value is rejected
    And no session is started

    Examples:
      | minutes |
      | 0       |
      | -5      |

  Scenario Outline: Duration.clamp rejects non-positive seconds
    Given a raw duration of <input> seconds
    When Duration.clamp(<input>) is evaluated
    Then the result is nil
    And the SessionController treats it as a no-op that stays idle and schedules no notification

    Examples:
      | input |
      | 0     |
      | -5    |

  Scenario: Duration.clamp passes a positive duration through unchanged
    Given a raw duration of 600 seconds
    When Duration.clamp(600) is evaluated
    Then the result is exactly 600

  Scenario: Duration.clamp caps at the 24-hour session ceiling
    Given a raw duration one second above Duration.maxSeconds
    When Duration.clamp is evaluated
    Then the result is exactly Duration.maxSeconds (86400)

  Scenario: Duration.cap floors a negative duration at zero
    Given a raw duration of -1 seconds
    When Duration.cap(-1) is evaluated
    Then the result is exactly 0

  Scenario: Duration.cap leaves an in-range duration unchanged
    Given a raw duration of 100 seconds
    When Duration.cap(100) is evaluated
    Then the result is exactly 100

  Scenario: Duration.add sums two durations
    Given a remaining duration of 500 seconds and an extension of 300 seconds
    When Duration.add(500, 300) is evaluated
    Then the result is exactly 800

  Scenario: Duration.add is overflow-safe at the integer ceiling
    Given a remaining duration of Int.max seconds and an extension of 1 second
    When Duration.add(Int.max, 1) is evaluated
    Then the result does not overflow or trap
    And the result is clamped to Duration.maxSeconds

  Scenario: Minutes that would overflow when converted to seconds are rejected
    Given the user enters a custom duration of Int.max minutes
    When the value is converted to seconds
    Then the multiplication reports overflow
    And the result is nil, a no-op — not a trap and not a wrapped value
