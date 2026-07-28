// Fakes.swift
// Deterministic test doubles for every port. Compiled into the test bundle only
// (never the coverage dylib), so these are not subject to the 100% gate.

import Foundation

@testable import NoDozeCore

struct FakeError: Error {}

/// Records caffeinate spawns/stops; can simulate immediate-exit and termination.
final class FakeEngine: SleepPreventing {
    struct StartCall: Equatable {
        let epoch: UInt64
        let arguments: [String]
    }

    private(set) var startCalls: [StartCall] = []
    private(set) var stopped: [UInt64] = []
    private var handlers: [UInt64: () -> Void] = [:]
    /// Epochs whose `start` returns false (simulate a child that exits immediately).
    var failingEpochs: Set<UInt64> = []

    func start(epoch: UInt64, arguments: [String]) -> Bool {
        startCalls.append(StartCall(epoch: epoch, arguments: arguments))
        return !failingEpochs.contains(epoch)
    }

    func stop(epoch: UInt64) {
        stopped.append(epoch)
    }

    func setTerminationHandler(epoch: UInt64, _ handler: (() -> Void)?) {
        handlers[epoch] = handler
    }

    /// Test helper: simulate the child for `epoch` exiting on its own.
    func fireTermination(epoch: UInt64) {
        handlers[epoch]?()
    }

    var lastArguments: [String]? { startCalls.last?.arguments }
    func hasHandler(epoch: UInt64) -> Bool { handlers[epoch] != nil }
}

/// A clock whose monotonic and wall components can be set independently.
final class FakeClock: MonotonicClock {
    var mono: MonoInstant
    var wall: Date

    init(monoSeconds: Int = 0, wallSeconds: Int = 0) {
        self.mono = MonoInstant(nanos: UInt64(monoSeconds) * 1_000_000_000)
        self.wall = Date(timeIntervalSince1970: TimeInterval(wallSeconds))
    }

    func nowMono() -> MonoInstant { mono }
    func wallNow() -> Date { wall }

    /// Advance both clocks (simulating real time / sleep passing).
    func advance(seconds: Int) {
        mono = mono.adding(seconds: seconds)
        wall = wall.addingTimeInterval(TimeInterval(seconds))
    }
}

/// Records timer requests; lets a test fire the one-shot and the periodic tick.
final class FakeCancellable: Cancellable {
    private(set) var cancelled = false
    func cancel() { cancelled = true }
}

final class FakeScheduler: Scheduler {
    private(set) var scheduledAfter: [Int] = []
    private(set) var everySeconds: [Int] = []
    private var oneShot: (() -> Void)?
    private var periodic: (() -> Void)?
    private(set) var oneShotHandle: FakeCancellable?
    private(set) var periodicHandle: FakeCancellable?

    func schedule(after seconds: Int, _ handler: @escaping () -> Void) -> Cancellable {
        scheduledAfter.append(seconds)
        oneShot = handler
        let handle = FakeCancellable()
        oneShotHandle = handle
        return handle
    }

    func every(seconds: Int, _ handler: @escaping () -> Void) -> Cancellable {
        everySeconds.append(seconds)
        periodic = handler
        let handle = FakeCancellable()
        periodicHandle = handle
        return handle
    }

    private var debounce: (() -> Void)?
    private(set) var debouncedMilliseconds: [Int] = []
    private(set) var debounceHandle: FakeCancellable?

    func schedule(afterMilliseconds milliseconds: Int, _ handler: @escaping () -> Void) -> Cancellable {
        debouncedMilliseconds.append(milliseconds)
        debounce = handler
        let handle = FakeCancellable()
        debounceHandle = handle
        return handle
    }

    /// Test helper: let a pending debounce window elapse.
    func fireDebounce() { debounce?() }

    func fireOneShot() { oneShot?() }
    func fireTick() { periodic?() }
}

final class FakePID: PIDProviding {
    var currentPID: Int32
    init(_ pid: Int32 = 4242) { currentPID = pid }
}

final class FakeLoginItem: LoginItemControlling {
    var rawStatus: LoginItemRawStatus
    var registerError: Error?
    var unregisterError: Error?
    private(set) var registerCount = 0
    private(set) var unregisterCount = 0

    init(rawStatus: LoginItemRawStatus = .notRegistered) {
        self.rawStatus = rawStatus
    }

    func register() throws {
        registerCount += 1
        if let registerError {
            throw registerError
        }
        rawStatus = .enabled
    }

    func unregister() throws {
        unregisterCount += 1
        if let unregisterError {
            throw unregisterError
        }
        rawStatus = .notRegistered
    }
}

final class FakeKeyValueStore: KeyValueStore {
    private var strings: [String: String] = [:]
    private var bools: [String: Bool] = [:]
    private var ints: [String: Int] = [:]

    func string(forKey key: String) -> String? { strings[key] }
    func bool(forKey key: String) -> Bool? { bools[key] }
    func integer(forKey key: String) -> Int? { ints[key] }
    func set(_ value: String, forKey key: String) { strings[key] = value }
    func set(_ value: Bool, forKey key: String) { bools[key] = value }
    func set(_ value: Int, forKey key: String) { ints[key] = value }
}

final class FakeNotifier: Notifying {
    private(set) var scheduled: [Int: UInt64] = [:]
    private(set) var scheduledEpochs: [UInt64] = []
    private(set) var cancelled: [UInt64] = []
    private(set) var autoOffCount = 0
    private(set) var updateVersions: [String] = []

    func scheduleEnd(after seconds: Int, epoch: UInt64) {
        scheduled[seconds] = epoch
        scheduledEpochs.append(epoch)
    }

    func cancelEnd(epoch: UInt64) {
        cancelled.append(epoch)
    }

    func notifyAutoOff() {
        autoOffCount += 1
    }

    func notifyUpdateAvailable(version: String) {
        updateVersions.append(version)
    }
}

final class FakePowerObserver: SystemPowerObserving {
    var onWillSleep: (() -> Void)?
    var onDidWake: (() -> Void)?
    var onLowPower: ((BatterySnapshot) -> Void)?
    private(set) var started = false
    func start() { started = true }
}

/// Records update-check fetches, including whether the cache was bypassed.
final class FakeReleaseChecker: ReleaseChecking {
    var release = GitHubRelease(tagName: "v9.9.9", zipAssetURL: "https://github.com/a/NoDoze-universal.zip", zipAssetDigest: nil)
    var error: Error?
    private(set) var bypassedCache: [Bool] = []

    func fetchLatest(bypassingCache: Bool) async throws -> GitHubRelease {
        bypassedCache.append(bypassingCache)
        if let error {
            throw error
        }
        return release
    }
}

final class FakeUpdateInstaller: UpdateInstalling {
    private(set) var calls: [(url: String, digest: String?, signature: String?)] = []

    func downloadAndInstall(from urlString: String, expectedDigest: String?, signatureURL: String?) async throws {
        calls.append((urlString, expectedDigest, signatureURL))
    }
}
