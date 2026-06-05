# Maps to: Tests/DurationFormatterTests.swift
# Owning logic file: Sources/DurationFormatter.swift
# Acceptance criterion: AC-12 (RFC 0001 §7); ADR 0006 (100% region/line/function gate)
Feature: See a correct, never-broken countdown
  As someone keeping my Mac awake for a fixed duration
  I want the remaining time rendered as a correct, well-formed clock string in the popover and a coarse label in the menu bar
  So that I always trust how much longer NoDoze will hold the assertion, and never see a malformed value like "00:-5"

  Background:
    Given NoDoze is installed and running as a menu-bar agent
    And the pure DurationFormatter is the single source of all displayed countdown strings

  Scenario: Format a sub-hour remaining time as mm:ss
    Given a remaining duration of 541 seconds
    When secondsToClock(541) is evaluated
    Then the result is "09:01"
    And the minutes and seconds fields are each zero-padded to two digits

  Scenario: Format a multi-hour remaining time as h:mm:ss
    Given a remaining duration of 7325 seconds
    When secondsToClock(7325) is evaluated
    Then the result is "2:02:05"
    And the hours field is unpadded while the minutes and seconds fields are zero-padded to two digits

  Scenario: Format a zero remaining time as 00:00
    Given a remaining duration of 0 seconds
    When secondsToClock(0) is evaluated
    Then the result is "00:00"
    And no negative or malformed field is produced

  Scenario: Clamp a negative remaining time to 00:00
    Given a remaining duration of -5 seconds
    When secondsToClock(-5) is evaluated
    Then the result is "00:00"
    And the negative value is clamped to zero before formatting
    And the output never contains a negative field such as "00:-5"

  Scenario: Render the three-digit-hour path without truncation
    Given a remaining duration of 360000 seconds
    When secondsToClock(360000) is evaluated
    Then the hours field renders as "100" with three digits
    And the minutes and seconds fields remain zero-padded to two digits

  Scenario: Produce a coarse menu-bar label
    Given a remaining duration of 541 seconds
    When coarseRemainingLabel(541) is evaluated
    Then the result is "9m"
    And the seconds component is dropped so the throttled menu-bar glyph stays compact
