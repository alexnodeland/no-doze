# Maps to: Tests/UpdateCheckTests.swift
# Owning logic file: Sources/UpdateCheck.swift (pickUpdate(current:release:), compareVersions)
# Traces to: RFC 0001 AC-14 (../rfcs/0001-nodoze.md) and ADR 0018? — see RFC §6.1 F18, §7 AC-14.
Feature: Know when a new version is available
  As a NoDoze user
  I want NoDoze to compare my installed version against the latest GitHub Release
  So that I learn a newer NoDoze.app is downloadable without ever being misled by a release that has no usable asset

  # NoDoze checks GitHub Releases (alexnodeland/no-doze) for updates daily and via a
  # "Check for Updates" button. The network fetch lives in the excluded ReleaseChecker
  # io-shim; the *decision* — pickUpdate(current:release:) in UpdateCheck.swift — is pure,
  # fully synchronous, and in the hard 100% region/line/function coverage gate. No async
  # assertions appear in any scenario below: the release is supplied as already-fetched data.

  Background:
    Given NoDoze is installed and running as a menu-bar agent
    And the update decision is computed by the synchronous function pickUpdate(current:release:)

  Scenario: A newer release with a .zip asset is reported as available with a download URL
    Given the installed version is "1.0.0"
    And the latest GitHubRelease has tag "v1.1.0"
    And that release has an asset named "NoDoze-universal.zip"
    When pickUpdate(current: "1.0.0", release:) is evaluated
    Then an update is reported as available
    And the result's downloadURL is the URL of the "NoDoze-universal.zip" asset
    And the decision is reached synchronously without any network call

  Scenario: An identical release version reports no update
    Given the installed version is "1.2.0"
    And the latest GitHubRelease has tag "1.2.0"
    When pickUpdate(current: "1.2.0", release:) is evaluated
    Then no update is reported as available
    And compareVersions("1.2.0", "1.2.0") is orderedSame

  Scenario: An older release version reports no update
    Given the installed version is "1.2.0"
    And the latest GitHubRelease has tag "1.1.0"
    When pickUpdate(current: "1.2.0", release:) is evaluated
    Then no update is reported as available

  Scenario: A leading "v" is stripped from the tag before comparison
    Given the installed version is "1.1.0"
    And the latest GitHubRelease has tag "v1.1.0"
    When pickUpdate(current: "1.1.0", release:) is evaluated
    Then the tag's leading "v" is stripped before comparison
    And compareVersions("1.1.0", "1.1.0") is orderedSame
    And no update is reported as available

  Scenario: A newer release with no .zip asset reports available but a nil download URL
    Given the installed version is "1.0.0"
    And the latest GitHubRelease has tag "v1.1.0"
    And that release has no ".zip" asset
    When pickUpdate(current: "1.0.0", release:) is evaluated
    Then the result's downloadURL is nil
    And the decision is reached synchronously without any network call

  # --- Cache policy (UpdateScheduleTests) -------------------------------------

  Scenario: Pressing "Check Now" always reaches the network
    Given GitHub serves the releases endpoint with "cache-control: max-age=60"
    And a check ran less than a minute ago
    When the user presses "Check Now"
    Then the request ignores any locally cached response
    And a release published in the meantime is seen immediately

  Scenario: The daily automatic poll may use the cache
    Given the daily check is due
    When it runs
    Then it uses the normal protocol cache policy
    And nothing is waiting on the answer
