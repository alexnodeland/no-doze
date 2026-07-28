# Maps to: Tests/TriggerPolicyTests.swift, Tests/TriggerCoordinatorTests.swift
# Source: ADR 0016. AppMonitor/DisplayMonitor are excluded shims; the demand and
# the manual-vs-trigger resolution are pure and covered.
Feature: Automatic triggers
  As a macOS user
  I want NoDoze to keep my Mac awake automatically while certain apps run or an
  external display is connected
  So that long renders, calls, or presentations never get interrupted by sleep

  Background:
    Given NoDoze is installed and running as a menu-bar agent

  # --- TriggerPolicy: demand ---------------------------------------------

  Scenario: A watched app running demands awake
    Given the watched apps include "com.example.Render"
    And "com.example.Render" is running
    Then the trigger demand is true

  Scenario: An external display demands awake only when the trigger is enabled
    Given no watched app is running
    And an external display is connected
    When the external-display trigger is enabled
    Then the trigger demand is true
    When the external-display trigger is disabled
    Then the trigger demand is false

  Scenario: No conditions means no demand
    Given no watched app is running and no external-display trigger
    Then the trigger demand is false

  # --- TriggerCoordinator: manual vs trigger -----------------------------

  Scenario: A trigger starts a session only when idle
    Given the session is idle
    When the trigger demand becomes true
    Then NoDoze activates an indefinite session held by the trigger

  Scenario: A trigger stops only the session it started
    Given a trigger-held session is active
    When the trigger demand becomes false
    Then NoDoze returns to idle

  Scenario: Manual stop while a trigger still demands suppresses re-activation
    Given a trigger-held session is active
    When the user manually stops while the watched app is still running
    Then NoDoze stays idle even though the demand is still true
    When the watched app quits
    Then the suppression lifts
    And re-launching the watched app activates again

  Scenario: A trigger never stops a manually-held session
    Given the user manually started a session
    When the trigger demand becomes false
    Then the session stays active

  # --- A naturally-ended session hands back to a standing trigger --------

  Scenario: An expiring timed session hands control back to a still-standing trigger
    Given the watched app is running, so the trigger demand is true
    And the user manually started a 30-minute timed session
    When the timed session reaches its deadline and ends on its own
    Then the trigger demand is re-evaluated once the idle state has been committed
    And NoDoze activates an indefinite trigger-held session
    And the Mac does not sleep while the watched app is still running

  Scenario: A manual stop is not undone by the same re-evaluation
    Given the watched app is running, so the trigger demand is true
    And a session is active
    When the user manually stops it, or toggles it off with the global hotkey
    Then the suppression is recorded BEFORE the controller ends the session
    And the re-evaluation sees the suppression and leaves NoDoze idle

  Scenario: Low-battery auto-off is not undone by a standing trigger
    Given the watched app is running, so the trigger demand is true
    And a session is active
    When low-battery auto-off turns the session off
    Then no session-ended hand-back is emitted for an auto-off
    And NoDoze stays idle so the battery is actually spared
