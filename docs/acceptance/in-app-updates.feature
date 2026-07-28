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

  # --- What the installer will and will not accept (UpdatePlanTests) ----------
  # The installer replaces the running application and rm -rf's the old bundle,
  # so these are the checks standing between a release feed and that command.

  Scenario Outline: A download is vetted before anything is fetched
    Given a release advertises the asset "<url>"
    When the installer validates it
    Then the outcome is "<verdict>"

    Examples:
      | url                                                      | verdict        |
      | https://github.com/a/releases/download/v1/NoDoze.zip     | accepted       |
      | https://objects.githubusercontent.com/x/NoDoze.zip       | accepted       |
      | http://github.com/a/NoDoze.zip                           | insecureScheme |
      | https://evil.example.com/NoDoze.zip                      | unexpectedHost |
      | https://github.com.evil.example/NoDoze.zip               | unexpectedHost |
      | https://github.com/a/installer.dmg                       | notAZipAsset   |
      | file:///tmp/NoDoze.zip                                   | malformedURL   |

  Scenario: The swap command refuses a path it cannot safely quote
    Given the installed bundle path contains a quote, backtick, "$", or shell metacharacter
    When the installer builds the bundle-swap command
    Then no command is produced and the install fails loudly
    And no interpolated "rm -rf" is ever executed against an unvetted path

  Scenario: The swap command waits for the old process before replacing anything
    Given a valid staged bundle and installed path
    When the bundle-swap command is built
    Then it waits for the running process id to exit before the "rm -rf"
    And it then moves the staged bundle into place, clears quarantine, and relaunches

  Scenario: Vetting the download is not the same as authenticating it
    Given the download passed validation
    Then integrity still rests on HTTPS and GitHub, not on a signature (ADR 0018)
    And this is a documented, accepted limitation until notarization and Sparkle land

  # --- Verifying what was downloaded (UpdatePlanTests) ------------------------

  Scenario: The downloaded asset must match the digest the release published
    Given the release lists the asset digest "sha256:<hex>"
    When the download completes
    Then its SHA-256 is computed and compared against that digest
    And a mismatch aborts the install before anything is unpacked

  Scenario Outline: A digest that cannot be trusted fails closed
    Given the release advertises the digest "<digest>"
    When the installer prepares to download
    Then it refuses with "<verdict>" before fetching anything

    Examples:
      | digest              | verdict                    |
      | (absent)            | missingDigest              |
      | deadbeef            | malformedDigest            |
      | sha256:tooshort     | malformedDigest            |
      | md5:<32 hex>        | unsupportedDigestAlgorithm |
      | sha512:<hex>        | unsupportedDigestAlgorithm |

  Scenario: A matching digest is integrity, not authenticity
    Given the digest matched
    Then a corrupted, truncated, or post-publication-swapped asset is rejected
    But the digest and the payload come from the same origin
    And a compromised publishing account could supply a matching pair
    And real authenticity still awaits the signature in ADR 0018's follow-up

  # --- Authenticity (UpdateSignatureTests) ------------------------------------
  # The digest proves the bytes are what the release advertised. Only a signature
  # made with a key GitHub never sees proves the release came from the maintainer.

  Scenario: A build with no compiled-in public key installs on the digest alone
    Given this build has no trusted public key
    When an update is verified
    Then no signature is required
    And the SHA-256 digest check still applies

  Scenario: A build with a public key requires a valid signature
    Given this build has a trusted Ed25519 public key compiled in
    When the release carries a signature that verifies over the asset digest
    Then the install proceeds

  Scenario Outline: An enforcing build refuses anything it cannot verify
    Given this build has a trusted Ed25519 public key compiled in
    When the release offers "<signature>"
    Then the install is refused with "<verdict>"

    Examples:
      | signature                  | verdict            |
      | (none)                     | missingSignature   |
      | (empty or whitespace)      | missingSignature   |
      | not valid base64           | malformedSignature |
      | base64 of 63 bytes         | malformedSignature |
      | a signature by another key | invalidSignature   |

  Scenario: Enforcement cannot be revoked over the network
    Given a shipped build has a public key compiled into it
    When an attacker controls the release feed
    Then they cannot remove the key from the copy already on the user's disk
    And that build requires a valid signature for every future update

  Scenario: What is signed is the verified digest, not the raw archive
    Given the downloaded bytes have already been checked against the release digest
    Then the signature is verified over that lowercase hex digest as ASCII
    And the archive never has to be held in memory to verify it
