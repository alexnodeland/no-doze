// CaffeinateArguments.swift
// Pure builder for the caffeinate argument vector (ADR 0001, 0003).
// In coverage. Imports only Foundation.

import Foundation

/// Which power assertions caffeinate should hold.
///
/// `-i` (prevent system idle sleep) is *always* present — it is what "keep my
/// Mac awake" means. `-d` (keep the display on) is on by default and dropped by
/// "allow display sleep". `-s` (prevent system sleep, AC-only) backs the
/// explicitly AC-only "keep awake with lid closed" toggle (ADR 0003).
struct AssertionFlags: Equatable {
    var preventDisplaySleep: Bool
    var preventDiskIdle: Bool
    var clamshellAC: Bool

    init(preventDisplaySleep: Bool, preventDiskIdle: Bool = false, clamshellAC: Bool) {
        self.preventDisplaySleep = preventDisplaySleep
        self.preventDiskIdle = preventDiskIdle
        self.clamshellAC = clamshellAC
    }

    /// Default: screen-on, system awake (`-d -i`).
    static let fullyAwake = AssertionFlags(preventDisplaySleep: true, clamshellAC: false)
    /// System awake but the display may dim/sleep (`-i`).
    static let allowDisplaySleep = AssertionFlags(preventDisplaySleep: false, clamshellAC: false)
}

/// Build the caffeinate argv. `seconds == nil` is indefinite (no `-t`). The argv
/// *always* ends with `-w <pid>` so an orphaned assertion is impossible (ADR 0001).
func caffeinateArguments(flags: AssertionFlags, seconds: Int?, pid: Int32) -> [String] {
    var args: [String] = []
    if flags.preventDisplaySleep {
        args.append("-d")
    }
    args.append("-i")
    if flags.preventDiskIdle {
        args.append("-m")
    }
    if flags.clamshellAC {
        args.append("-s")
    }
    if let seconds {
        args.append("-t")
        args.append(String(seconds))
    }
    args.append("-w")
    args.append(String(pid))
    return args
}
