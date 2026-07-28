// SystemServices.swift
// IO-SHIMS (excluded from the coverage gate): the monotonic + wall clock, the
// run-loop timer scheduler, the live PID provider, and the UserDefaults store.

import Foundation

/// `mach_continuous_time` advances across system sleep (ADR 0002).
final class SystemMonotonicClock: MonotonicClock {
    private let numer: UInt64
    private let denom: UInt64

    init() {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        numer = UInt64(info.numer)
        denom = UInt64(info.denom)
    }

    func nowMono() -> MonoInstant {
        MonoInstant(nanos: mach_continuous_time() * numer / denom)
    }

    func wallNow() -> Date {
        Date()
    }
}

final class TimerCancellable: Cancellable {
    private var timer: Timer?
    init(_ timer: Timer) { self.timer = timer }
    func cancel() {
        timer?.invalidate()
        timer = nil
    }
}

final class TimerScheduler: Scheduler {
    func schedule(after seconds: Int, _ handler: @escaping () -> Void) -> Cancellable {
        let timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(seconds), repeats: false) { _ in handler() }
        return TimerCancellable(timer)
    }

    func every(seconds: Int, _ handler: @escaping () -> Void) -> Cancellable {
        let timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(seconds), repeats: true) { _ in handler() }
        return TimerCancellable(timer)
    }

    func schedule(afterMilliseconds milliseconds: Int, _ handler: @escaping () -> Void) -> Cancellable {
        let timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(milliseconds) / 1000, repeats: false) { _ in handler() }
        return TimerCancellable(timer)
    }
}

final class SystemPIDProvider: PIDProviding {
    var currentPID: Int32 { ProcessInfo.processInfo.processIdentifier }
}

final class UserDefaultsStore: KeyValueStore {
    private let defaults: UserDefaults
    init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }

    func string(forKey key: String) -> String? { defaults.string(forKey: key) }
    func bool(forKey key: String) -> Bool? { defaults.object(forKey: key) == nil ? nil : defaults.bool(forKey: key) }
    func integer(forKey key: String) -> Int? { defaults.object(forKey: key) == nil ? nil : defaults.integer(forKey: key) }
    func set(_ value: String, forKey key: String) { defaults.set(value, forKey: key) }
    func set(_ value: Bool, forKey key: String) { defaults.set(value, forKey: key) }
    func set(_ value: Int, forKey key: String) { defaults.set(value, forKey: key) }
}
