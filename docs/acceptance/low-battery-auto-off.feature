# Maps to: Tests/BatteryPolicyTests.swift (and Tests/SessionControllerTests.swift for the engine-stop/notify wiring)
Feature: Turn off automatically on low battery
  As a NoDoze user running on battery
  I want NoDoze to turn itself off when the battery gets low
  So that an active keep-awake session does not drain my Mac to empty

  Background:
    Given NoDoze is installed and running as a menu-bar agent
    And the low-battery threshold is 20 percent
    And the re-arm margin is 5 percent

  # --- Core auto-off decision (BatteryPolicy.shouldAutoOff) ---

  Scenario: Auto-off below the threshold while not charging
    Given a session is active
    And the battery is at 19 percent and not charging
    When the system reports the low-power battery snapshot
    Then BatteryPolicy.shouldAutoOff returns true
    And the engine is stopped
    And an auto-off notification is shown
    And NoDoze returns to idle

  Scenario: Auto-off exactly at the threshold boundary while not charging
    Given a session is active
    And the battery is at 20 percent and not charging
    When the system reports the low-power battery snapshot
    Then BatteryPolicy.shouldAutoOff returns true
    And the comparison is less-than-or-equal so the boundary auto-offs
    And NoDoze returns to idle

  Scenario: No auto-off while charging even below the threshold
    Given a session is active
    And the battery is at 15 percent and charging
    When the system reports the low-power battery snapshot
    Then BatteryPolicy.shouldAutoOff returns false
    And the engine keeps running
    And NoDoze stays active

  Scenario: No auto-off when there is no battery or the level is unknown
    Given a session is active
    And the battery snapshot reports no battery or an unknown level
    When the system reports the low-power battery snapshot
    Then BatteryPolicy.shouldAutoOff returns false
    And the engine keeps running
    And NoDoze stays active

  # --- Hysteresis: prevent threshold flapping (19 -> 20 -> 19) ---

  Scenario: After an auto-off at 19 percent, rising to 21 percent does not re-enable
    Given a session was auto-off at 19 percent and not charging
    And the auto-off latch is engaged
    When the battery rises to 21 percent and not charging
    Then BatteryPolicy does not re-enable the session
    And NoDoze stays idle
    And the auto-off latch remains engaged because 21 percent is not above the re-arm point

  Scenario: Re-arm only above low plus margin (25 percent)
    Given a session was auto-off at 19 percent and not charging
    And the auto-off latch is engaged
    When the battery rises above 25 percent
    Then the auto-off latch is cleared
    And NoDoze is allowed to be activated again
