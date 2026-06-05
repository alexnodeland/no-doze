# Maps to: Tests/UpdateScheduleTests.swift, Tests/UpdateCheckTests.swift
# Source: ADR 0018. The download/swap/relaunch is an excluded shim; the *when to
# check* and *whether it's an update* decisions are pure and covered.
Feature: In-app updates
  As a NoDoze user
  I want NoDoze to check for updates on its own and let me install them in one click
  So that I stay current without hunting the Releases page

  Background:
    Given NoDoze is installed and running as a menu-bar agent

  # --- UpdateSchedule: when to check -------------------------------------

  Scenario: A first-ever check is due
    Given NoDoze has never checked for updates
    Then an automatic check is due

  Scenario: A recent check is not due
    Given NoDoze checked one hour ago
    Then an automatic check is not due

  Scenario: A day-old check is due
    Given NoDoze last checked just over 24 hours ago
    Then an automatic check is due

  # --- UpdateCheck: whether it's an update (see update-check.feature) -----

  Scenario: A newer release with a universal zip is offered with a download URL
    Given the running version is "0.2.0"
    And the latest release is "v0.3.0" with a NoDoze-universal.zip asset
    Then an update is available
    And the user is shown an "Update & Relaunch" button and a notification

  Scenario: Auto-install is off by default
    Given an update is available
    And "install automatically" is off
    Then NoDoze waits for the user to click rather than relaunching unprompted
