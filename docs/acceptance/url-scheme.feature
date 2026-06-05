# Maps to: Tests/AwakeRouteTests.swift (parse + effect dispatch)
# Related logic under test: Sources/AwakeRoute.swift, Sources/Duration.swift (shared clamp)
# Owning ADR: docs/adr/0009-url-scheme-v1.md (nodoze:// ships in v1)
# RFC acceptance criterion: AC-11 in docs/rfcs/0001-nodoze.md
#
# Boundary note: AwakeRoute.parse(URL) -> AwakeRoute? and AwakeRoute.effect(for:) -> RouteEffect
# are pure, synchronous, and in the 100% coverage gate. Only the application(_:open:) hand-off
# in NoDozeApp.swift (excluded entry layer) actually opens the URL on the main actor.
Feature: Control NoDoze from scripts and Shortcuts
  As a power user automating my Mac
  I want to drive NoDoze through its nodoze:// URL scheme
  So that scripts, Shortcuts, and other apps can keep the Mac awake without touching the menu bar

  Background:
    Given NoDoze is installed and running as a menu-bar agent
    And the URL scheme "nodoze://" is registered for bundle identifier "com.alexnodeland.nodoze"
    And NoDoze parses an opened URL with the pure function AwakeRoute.parse(URL)
    And a recognized route is dispatched through the pure function AwakeRoute.effect(for:)
    And minutes are converted to seconds and run through the shared Duration.clamp before any session change

  Scenario: Start a timed session for an explicit number of minutes
    Given the URL "nodoze://start?minutes=30"
    When NoDoze parses the URL
    Then the route is .start(30)
    And the resulting RouteEffect activates a timed session of 1800 seconds

  Scenario: Start an indefinite session when no minutes are supplied
    Given the URL "nodoze://start"
    When NoDoze parses the URL
    Then the route is .startIndefinite
    And the resulting RouteEffect activates an indefinite session with no -t timeout

  Scenario: Stop the current session
    Given the URL "nodoze://stop"
    When NoDoze parses the URL
    Then the route is .stop
    And the resulting RouteEffect deactivates any active session and returns NoDoze to idle

  Scenario: Toggle the current session
    Given the URL "nodoze://toggle"
    When NoDoze parses the URL
    Then the route is .toggle
    And the resulting RouteEffect toggles NoDoze, activating the last preset when idle and deactivating when active

  Scenario: Extend an active timed session by an explicit number of minutes
    Given the URL "nodoze://extend?minutes=15"
    When NoDoze parses the URL
    Then the route is .extend(15)
    And the resulting RouteEffect extends the active timed session by 900 seconds

  Scenario: Negative minutes are clamped to a no-op
    Given the URL "nodoze://start?minutes=-5"
    When NoDoze parses the URL permissively
    And the parsed minutes are passed to AwakeRoute.effect(for:)
    Then Duration.clamp rejects the non-positive value
    And the resulting RouteEffect is a no-op
    And no caffeinate process is spawned and NoDoze stays in its current state

  Scenario: Zero minutes are clamped to a no-op
    Given the URL "nodoze://start?minutes=0"
    When NoDoze parses the URL permissively
    And the parsed minutes are passed to AwakeRoute.effect(for:)
    Then Duration.clamp rejects the non-positive value
    And the resulting RouteEffect is a no-op
    And no caffeinate process is spawned and NoDoze stays in its current state

  Scenario: Non-numeric minutes are clamped to a no-op
    Given the URL "nodoze://start?minutes=abc"
    When NoDoze parses the URL permissively
    Then the minutes value parses to nil
    And the resulting RouteEffect is a no-op
    And no caffeinate process is spawned and NoDoze stays in its current state

  Scenario: Overflowing minutes are clamped to a no-op
    Given the URL "nodoze://start?minutes=99999999999999999999"
    When NoDoze parses the URL permissively
    Then the minutes value overflows Int and parses to nil
    And the resulting RouteEffect is a no-op
    And no caffeinate process is spawned and NoDoze stays in its current state

  Scenario: An https URL is ignored
    Given the URL "https://start?minutes=30"
    When NoDoze parses the URL
    Then AwakeRoute.parse returns nil
    And the URL is ignored and NoDoze stays in its current state

  Scenario: A caffeine scheme URL is ignored
    Given the URL "caffeine://start?minutes=30"
    When NoDoze parses the URL
    Then AwakeRoute.parse returns nil
    And the URL is ignored and NoDoze stays in its current state
