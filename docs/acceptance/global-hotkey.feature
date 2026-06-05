# Maps to: Tests/HotkeyTests.swift
# Source: ADR 0017. The Carbon registration is an excluded shim; the Hotkey value
# and its display string are pure and covered.
Feature: Global toggle hotkey
  As a macOS user
  I want a global keyboard shortcut that toggles NoDoze
  So that I can keep my Mac awake without reaching for the menu bar

  Background:
    Given NoDoze is installed and running as a menu-bar agent

  Scenario: The default hotkey is control-option-D
    Given the default hotkey
    Then its key code is 2
    And its key label is "D"
    And its modifiers are control and option
    And its display string is "⌃⌥D"

  Scenario: The display string renders all modifiers in order
    Given a hotkey for key "A" with control, option, shift, and command
    Then its display string is "⌃⌥⇧⌘A"

  Scenario: The display string omits absent modifiers
    Given a hotkey for key "A" with no modifiers
    Then its display string is "A"

  Scenario: Pressing the hotkey toggles the session
    Given the global hotkey is enabled
    When the user presses ⌃⌥D while idle
    Then NoDoze activates an indefinite session
    When the user presses ⌃⌥D while awake
    Then NoDoze returns to idle
