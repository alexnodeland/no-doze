// Ports.swift
// The protocols (hexagonal "ports") through which the pure core reaches the
// outside world. Real conformances are thin shims (excluded from coverage);
// tests use fakes. In coverage. Imports only Foundation.

import Foundation

/// A handle that cancels a scheduled timer.
protocol Cancellable: AnyObject {
    func cancel()
}

/// Spawns and stops `caffeinate` children, keyed by session epoch so that a
/// spawn-before-kill handoff can briefly hold two children (ADR 0001, 0013).
protocol SleepPreventing: AnyObject {
    /// Spawn a caffeinate child for `epoch`. Returns `true` only if the child is
    /// confirmed alive (start-confirmation, ADR 0013).
    func start(epoch: UInt64, arguments: [String]) -> Bool
    /// SIGTERM the child for `epoch`, if any.
    func stop(epoch: UInt64)
    /// Install (or clear, with `nil`) the unexpected-termination callback for
    /// `epoch`. Cleared before any deliberate `stop` so it never double-fires.
    func setTerminationHandler(epoch: UInt64, _ handler: (() -> Void)?)
}

/// The monotonic + wall clocks (ADR 0002).
protocol MonotonicClock: AnyObject {
    /// Authoritative, sleep-surviving instant for remaining-time math.
    func nowMono() -> MonoInstant
    /// Display-only wall clock for "expires at HH:MM".
    func wallNow() -> Date
}

/// A cancellable one-shot timer used for UI ticks and session expiry.
protocol Scheduler: AnyObject {
    /// Fire `handler` once after `seconds`. Returns a handle to cancel it.
    func schedule(after seconds: Int, _ handler: @escaping () -> Void) -> Cancellable
    /// Fire `handler` every `seconds` until cancelled. Returns a handle.
    func every(seconds: Int, _ handler: @escaping () -> Void) -> Cancellable
    /// Fire `handler` once after `milliseconds`. Sub-second granularity is needed
    /// only for the extend debounce, which coalesces rapid taps (ADR 0013).
    func schedule(afterMilliseconds milliseconds: Int, _ handler: @escaping () -> Void) -> Cancellable
}

/// Provides the host app's live process id, read at spawn for `-w <pid>`.
protocol PIDProviding: AnyObject {
    var currentPID: Int32 { get }
}

/// Login-item control via `SMAppService` (ADR 0008).
protocol LoginItemControlling: AnyObject {
    var rawStatus: LoginItemRawStatus { get }
    func register() throws
    func unregister() throws
}

/// The raw `SMAppService.Status` cases, mapped to a pure result by
/// `LoginItemStatus.resolve` (ADR 0008).
enum LoginItemRawStatus: Equatable {
    case enabled
    case notRegistered
    case requiresApproval
    case notFound
}

/// Checks GitHub Releases for updates. Async; never in coverage.
protocol ReleaseChecking: AnyObject {
    /// `bypassingCache` forces a network round-trip; see `UpdateCheckTrigger`.
    func fetchLatest(bypassingCache: Bool) async throws -> GitHubRelease
}

/// Downloads an update zip, swaps the running app bundle, and relaunches. Async;
/// never in coverage (see ADR 0018).
protocol UpdateInstalling: AnyObject {
    /// `expectedDigest` is GitHub's `"sha256:<hex>"` for the asset. The installer
    /// verifies the bytes it downloaded against it and refuses to install on any
    /// mismatch, or if it is absent. `signatureURL` is the detached `.sig` asset,
    /// required when this build has a trusted public key compiled in.
    func downloadAndInstall(from urlString: String, expectedDigest: String?, signatureURL: String?) async throws
}

/// A minimal GitHub Release used by the synchronous update decision (ADR 0009 logic).
struct GitHubRelease: Equatable {
    let tagName: String
    /// Download URL of the universal `.zip` asset, if present.
    let zipAssetURL: String?
    /// The asset digest GitHub publishes alongside it, verbatim (`"sha256:<hex>"`).
    /// Checked against the bytes actually downloaded before anything is installed.
    var zipAssetDigest: String?
    /// Download URL of the detached `.sig` asset, when the release carries one.
    var signatureAssetURL: String?
}

/// A point-in-time battery reading (ADR 0014).
struct BatterySnapshot: Equatable {
    let isPresent: Bool
    let isCharging: Bool
    let percent: Int
}

/// Observes system power transitions and battery level.
protocol SystemPowerObserving: AnyObject {
    var onWillSleep: (() -> Void)? { get set }
    var onDidWake: (() -> Void)? { get set }
    var onLowPower: ((BatterySnapshot) -> Void)? { get set }
    func start()
}

/// A persisted key-value store (settings). Real impl wraps `UserDefaults`.
protocol KeyValueStore: AnyObject {
    func string(forKey key: String) -> String?
    func bool(forKey key: String) -> Bool?
    func integer(forKey key: String) -> Int?
    func set(_ value: String, forKey key: String)
    func set(_ value: Bool, forKey key: String)
    func set(_ value: Int, forKey key: String)
}

/// Fires / cancels the end-of-session notification, keyed by epoch.
protocol Notifying: AnyObject {
    func scheduleEnd(after seconds: Int, epoch: UInt64)
    func cancelEnd(epoch: UInt64)
    func notifyAutoOff()
    func notifyUpdateAvailable(version: String)
}
