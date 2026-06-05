# Maps to: Tests/LoginItemStatusTests.swift, Tests/SettingsTests.swift
# Logic under test: Sources/LoginItemStatus.swift (resolve), Sources/Settings.swift
# RFC: ../rfcs/0001-nodoze.md (AC-9 Launch at login); ADR 0008 (../adr/0008-smappservice-login-item.md)
Feature: Start NoDoze automatically at login
  As a NoDoze user
  I want NoDoze to launch automatically when I log in
  So that the Mac stays awake on my terms without my having to open the app each session

  Background:
    Given NoDoze is installed and running as a menu-bar agent
    And launch-at-login is mediated by the LoginItemControlling port
    And the raw login-item status is mapped by the pure LoginItemStatus.resolve function

  # --- SettingsTests.swift: the toggle drives the port ---

  Scenario: Enabling the toggle registers the login item
    Given the "Launch at login" toggle is off
    When the user turns the toggle on
    Then register() is called on the LoginItemControlling port
    And the persisted setting reflects the enabled state
    And the toggle is shown as on

  Scenario: Disabling the toggle unregisters the login item
    Given the "Launch at login" toggle is on
    When the user turns the toggle off
    Then unregister() is called on the LoginItemControlling port
    And the persisted setting reflects the disabled state
    And the toggle is shown as off

  Scenario: A thrown error while enabling reverts the toggle
    Given the "Launch at login" toggle is off
    And register() will throw an error
    When the user turns the toggle on
    Then the error is surfaced
    And the toggle reverts to off
    And the persisted setting remains disabled

  Scenario: A thrown error while disabling reverts the toggle
    Given the "Launch at login" toggle is on
    And unregister() will throw an error
    When the user turns the toggle off
    Then the error is surfaced
    And the toggle reverts to on
    And the persisted setting remains enabled

  # --- LoginItemStatusTests.swift: pure resolve() maps every raw status arm ---

  Scenario: Enabled raw status resolves to enabled
    Given the raw login-item status is .enabled
    When LoginItemStatus.resolve is evaluated
    Then isEnabled is true
    And needsApproval is false
    And no relocation guidance is shown

  Scenario: Not-registered raw status resolves to off
    Given the raw login-item status is .notRegistered
    When LoginItemStatus.resolve is evaluated
    Then isEnabled is false
    And needsApproval is false
    And no relocation guidance is shown

  Scenario: Requires-approval raw status resolves to a System Settings hint
    Given the raw login-item status is .requiresApproval
    When LoginItemStatus.resolve is evaluated
    Then isEnabled is false
    And needsApproval is true
    And a System Settings hint to approve the login item is shown

  Scenario: Not-found raw status resolves to move-to-Applications guidance
    Given the raw login-item status is .notFound
    When LoginItemStatus.resolve is evaluated
    Then isEnabled is false
    And needsApproval is false
    And guidance to move NoDoze.app to /Applications is shown
