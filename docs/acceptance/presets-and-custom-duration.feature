# Maps to: Tests/PresetTests.swift and Tests/DurationTests.swift
# Pure logic under test: Sources/Preset.swift, Sources/Duration.swift
# Related: RFC 0001 (../rfcs/0001-nodoze.md) §6.1 F2/F3/F4, §7 AC-1; ADR 0001/ADR 0012.
Feature: Pick a duration quickly
  As a NoDoze user
  I want to choose a preset, a custom duration, or indefinite from the menu bar
  So that I can keep my Mac awake for exactly as long as I intend, with no surprising
  or unsafe durations reaching the caffeinate engine.

  Background:
    Given NoDoze is installed and running as a menu-bar agent
    And the duration logic is exercised through the pure types Preset and Duration

  # ----------------------------------------------------------------------------
  # PresetTests.swift — preset set maps to exact seconds; indefinite maps to nil
  # ----------------------------------------------------------------------------

  Scenario Outline: Each fixed preset maps to its exact number of seconds
    Given the fixed v1 preset set 5/10/15/30 min and 1/2/4 hr
    When the preset "<preset>" is resolved to seconds
    Then the result is exactly <seconds>

    Examples:
      | preset | seconds |
      | 5 min  | 300     |
      | 10 min | 600     |
      | 15 min | 900     |
      | 30 min | 1800    |
      | 1 hr   | 3600    |
      | 2 hr   | 7200    |
      | 4 hr   | 14400   |

  Scenario: The indefinite preset has no finite duration
    Given the fixed v1 preset set
    When the indefinite preset is resolved to seconds
    Then the result is nil
    And the planner emits a spawn without a "-t" flag

  Scenario: Each preset exposes a human-readable label
    Given the fixed v1 preset set
    When the labels for all presets are read
    Then each label is human-readable
    And the labels are "5 min", "10 min", "15 min", "30 min", "1 hr", "2 hr", "4 hr", and "Indefinite"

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

  # ----------------------------------------------------------------------------
  # DurationTests.swift — Duration.clamp / cap / overflow-safe add
  # ----------------------------------------------------------------------------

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

  Scenario: Duration.cap enforces a maximum duration
    Given a raw duration of 100000 seconds and a cap of 14400 seconds
    When Duration.cap(100000, max: 14400) is evaluated
    Then the result is exactly 14400

  Scenario: Duration.cap leaves an in-range duration unchanged
    Given a raw duration of 1800 seconds and a cap of 14400 seconds
    When Duration.cap(1800, max: 14400) is evaluated
    Then the result is exactly 1800

  Scenario: Duration.add sums two durations
    Given a remaining duration of 500 seconds and an extension of 300 seconds
    When Duration.add(500, 300) is evaluated
    Then the result is exactly 800

  Scenario: Duration.add is overflow-safe at the integer ceiling
    Given a remaining duration of Int.max seconds and an extension of 300 seconds
    When Duration.add(Int.max, 300) is evaluated
    Then the result does not overflow or trap
    And the result is clamped to Int.max
