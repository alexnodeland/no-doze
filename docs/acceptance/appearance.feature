# Maps to: Tests/SettingsTests.swift
Feature: Match light or dark mode
  As a NoDoze user
  I want NoDoze to follow my system appearance or let me pin Light or Dark
  So that the menu-bar popover and settings window match the look I expect

  Background:
    Given NoDoze is installed and running as a menu-bar agent
    And the Settings model is backed by an in-memory key-value store

  Scenario: Appearance defaults to System
    Given the in-memory store has no persisted appearance value
    When the Settings model is loaded from the store
    Then the appearance is "System"

  Scenario: Appearance round-trips Light through the store
    Given the Settings model is loaded from the store
    When the appearance is set to "Light"
    Then the in-memory store persists the appearance as "Light"
    And reloading the Settings model from the store yields an appearance of "Light"

  Scenario: Appearance round-trips Dark through the store
    Given the Settings model is loaded from the store
    When the appearance is set to "Dark"
    Then the in-memory store persists the appearance as "Dark"
    And reloading the Settings model from the store yields an appearance of "Dark"

  Scenario: Appearance round-trips System through the store
    Given the Settings model is loaded from the store
    And the appearance was previously set to "Dark"
    When the appearance is set to "System"
    Then the in-memory store persists the appearance as "System"
    And reloading the Settings model from the store yields an appearance of "System"
