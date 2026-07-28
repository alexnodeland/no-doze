# Maps to: Tests/TransitionPlannerTests.swift, Tests/SessionControllerTests.swift
# Source: RFC 0001 §7 (AC-1, AC-2, AC-3, AC-5) and hardened-design §6 BDD list.
Feature: Keep the Mac awake for a timed or indefinite session
  As a macOS user who needs the Mac to stay awake
  I want to activate NoDoze for a fixed duration or indefinitely from the menu bar
  So that the display and system never idle-sleep while I am working, and I am
  never lied to about whether a power assertion is actually held.

  Background:
    Given NoDoze is installed and running as a menu-bar agent
    And the session is idle with no caffeinate child and no scheduler armed
    And the menu-bar glyph shows the empty cup "cup.and.saucer"
    And the live process identifier provided at spawn is 4242

  # --- AC-1 / TransitionPlannerTests: timed activation ---------------------

  Scenario: Timed activation spawns caffeinate, arms the scheduler, and schedules a notification
    Given the monotonic clock reads instant T0
    And the assertion flags are the default "-d -i" (screen-on)
    When the user activates a session for 1800 seconds via argv "-d -i -t 1800 -w 4242"
    Then the planner emits, in order, spawn with argv ["-d", "-i", "-t", "1800", "-w", "4242"] under epoch e
    And armScheduler for 1800 seconds under epoch e
    And scheduleNotification for 1800 seconds under epoch e
    And the next state is awakeUntil with deadlineMono equal to T0 plus 1800 under epoch e
    And once the engine confirms a live start the menu-bar glyph fills to "cup.and.saucer.fill"

  # --- AC-2 / TransitionPlannerTests: indefinite activation ----------------

  Scenario: Indefinite activation spawns with no timeout and arms no scheduler
    Given the assertion flags are the default "-d -i" (screen-on)
    When the user activates an indefinite session
    Then the planner emits only spawn with argv ["-d", "-i", "-w", "4242"] under epoch e
    And no "-t" flag is present in the argv
    And no scheduler is armed
    And no expiry notification is scheduled
    And the next state is awakeIndefinite under epoch e
    And once the engine confirms a live start the menu-bar glyph fills to "cup.and.saucer.fill"
    And no countdown is displayed

  # --- AC-1 (clamp) / DurationTests + TransitionPlannerTests: centralized clamp ---

  Scenario: Activating a timed session of zero seconds is a clamped no-op
    When the user activates a session via argv "-d -i -t 0 -w 4242"
    Then Duration.clamp returns nil for 0 seconds
    And the planner emits no effects
    And nothing is spawned
    And no scheduler is armed
    And no notification is scheduled
    And the session stays idle
    And the menu-bar glyph stays the empty cup "cup.and.saucer"

  Scenario: Activating a timed session of a negative duration is a clamped no-op
    When the user activates a session of -5 seconds
    Then Duration.clamp returns nil for -5 seconds
    And the planner emits no effects
    And nothing is spawned
    And the session stays idle
    And the menu-bar glyph stays the empty cup "cup.and.saucer"

  # --- AC-3 / SessionControllerTests: start confirmation -------------------

  Scenario: A confirmed live start commits the awake state
    Given the engine reports a live start within the grace beat
    When the user activates a session for 1800 seconds via argv "-d -i -t 1800 -w 4242"
    Then the SessionController commits to awakeUntil under epoch e
    And the menu-bar glyph fills to "cup.and.saucer.fill"

  Scenario: An engine that exits immediately stays idle and surfaces an error
    Given the engine exits immediately at spawn so start returns false
    When the user activates a session for 1800 seconds via argv "-d -i -t 1800 -w 4242"
    Then the SessionController dispatches engineFailedToStart under epoch e
    And the planner emits cancelScheduler under epoch e
    And cancelNotification under epoch e
    And surfaceError
    And the session remains idle
    And the menu-bar glyph never shows "cup.and.saucer.fill"
    And the menu-bar glyph stays the empty cup "cup.and.saucer"

  Scenario: A failed start is visible to the user, not just to the controller
    Given the engine exits immediately at spawn so start returns false
    When the user activates a session
    Then surfaceError reaches the view model, which publishes startFailed
    And the popover shows "Couldn't start caffeinate. Try again."
    And any optimistically-displayed remaining time is reset to zero
    And the message clears the moment the user next asks for a session

  # --- F1 default behaviour / SessionControllerTests: bare toggle ----------

  Scenario: A bare toggle from idle activates an indefinite session
    Given the session is idle
    When the user invokes the bare toggle with no duration
    Then the planner emits only spawn with argv ["-d", "-i", "-w", "4242"] under epoch e
    And no "-t" flag is present in the argv
    And no scheduler is armed
    And the next state is awakeIndefinite under epoch e
    And once the engine confirms a live start the menu-bar glyph fills to "cup.and.saucer.fill"

  # --- Launch wiring (smoke-test.sh) ------------------------------------------

  Scenario: Everything that should happen at launch happens at launch
    Given NoDoze has just been launched and its menu-bar icon has NOT been clicked
    Then the nodoze:// URL scheme is already routed
    And the global hotkey is already registered, if enabled
    And the app and external-display trigger monitors are already running
    And the last session has already been restored, if that setting is on
    And the daily update check has already been scheduled
    # MenuBarExtra builds its content lazily, so `.onAppear` fires only on first
    # open. Launch wiring belongs in applicationDidFinishLaunching.

  Scenario: Session ids never repeat across idle gaps
    Given a session was started and then stopped
    When another session is started
    Then its id is strictly greater than every id issued before it
    And a callback left in flight by the earlier session is ignored, not mistaken for the new one
    And a spawn that failed still consumes its id
