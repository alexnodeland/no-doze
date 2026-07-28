// AwakeState.swift
// Pure value types at the heart of NoDoze's session state machine.
// In coverage. Imports only Foundation.

import Foundation

/// A monotonic instant, in nanoseconds from `mach_continuous_time`.
///
/// `mach_continuous_time` advances even while the system is asleep, and is
/// immune to wall-clock changes (NTP, DST, manual). It is the authoritative
/// basis for "time remaining" (ADR 0002).
struct MonoInstant: Equatable {
    let nanos: UInt64

    /// A new instant `seconds` later (negative seconds are treated as zero).
    func adding(seconds: Int) -> MonoInstant {
        let delta = UInt64(max(0, seconds)) &* 1_000_000_000
        return MonoInstant(nanos: nanos &+ delta)
    }

    /// Whole seconds from `now` until this instant, clamped at zero.
    func secondsRemaining(since now: MonoInstant) -> Int {
        guard nanos > now.nanos else { return 0 }
        return Int((nanos - now.nanos) / 1_000_000_000)
    }
}

/// How long to stay awake.
enum AwakeMode: Equatable {
    case indefinite
    case timed(seconds: Int)
}

/// The session state. `epoch` is a monotonically-increasing session id used as
/// the de-duplication key for callbacks (ADR 0012).
enum AwakeState: Equatable {
    case idle
    case awakeIndefinite(epoch: UInt64)
    case awakeUntil(deadline: MonoInstant, displayDeadline: Date, epoch: UInt64)

    /// The current session id, or `nil` when idle.
    var epoch: UInt64? {
        switch self {
        case .idle: return nil
        case .awakeIndefinite(let epoch): return epoch
        case .awakeUntil(_, _, let epoch): return epoch
        }
    }

    /// Whether a caffeinate child is (intended to be) running.
    var isActive: Bool {
        if case .idle = self { return false }
        return true
    }
}

/// Inputs to the session state machine.
enum Event: Equatable {
    case activate(AwakeMode)
    case deactivate
    case extend(seconds: Int)
    case tick
    case schedulerExpired(epoch: UInt64)
    case engineTerminated(epoch: UInt64)
    case lowPower(BatterySnapshot)
    case toggle
    case didWake
    case willSleep
    /// The assertion flags changed while a session may be running. The flags are
    /// read at spawn time, so a running session has to be re-spawned to adopt them.
    case flagsChanged
    case quit
}

/// Side effects the `TransitionPlanner` asks the `SessionController` to perform
/// via ports. Epoch-tagged effects address a specific session so the shims stay
/// dumb and the controller can route per-epoch (ADR 0012, ADR 0013).
enum Effect: Equatable {
    case spawn(argv: [String], epoch: UInt64)
    case stop(epoch: UInt64)
    case clearTerminationHandler(epoch: UInt64)
    case armScheduler(seconds: Int, epoch: UInt64)
    case cancelScheduler(epoch: UInt64)
    case scheduleNotification(seconds: Int, epoch: UInt64)
    case cancelNotification(epoch: UInt64)
    case fireEnded(epoch: UInt64)
    case publishRemaining(seconds: Int)
    case notifyAutoOff
}

/// The pure result of a transition: the next state plus the ordered effects.
struct Plan: Equatable {
    let nextState: AwakeState
    let effects: [Effect]
}
