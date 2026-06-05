// AwakeRoute.swift
// Pure parsing + dispatch for the nodoze:// URL scheme (ADR 0009).
// `parse` is permissive (keeps the raw minutes); `effect` clamps via the shared
// Duration boundary so -5/0/abc/overflow all collapse to a no-op. In coverage.

import Foundation

/// A parsed nodoze:// command. `minutes` is raw and may be invalid/non-positive;
/// clamping happens in `effect(for:)`.
enum AwakeRoute: Equatable {
    case start(minutes: Int)
    case startIndefinite
    case stop
    case toggle
    case extend(minutes: Int)
}

/// What the app should do for a route, after clamping.
enum RouteEffect: Equatable {
    case none
    case activateTimed(seconds: Int)
    case activateIndefinite
    case stop
    case toggle
    case extend(seconds: Int)
}

extension AwakeRoute {
    /// Parse a URL. Returns `nil` for a foreign scheme or unknown command.
    static func parse(_ url: URL) -> AwakeRoute? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            components.scheme == "nodoze"
        else {
            return nil
        }
        let minutesItem = components.queryItems?.first { $0.name == "minutes" }
        let hasMinutes = minutesItem != nil
        // Present-but-invalid (e.g. "abc", overflow) maps to 0 → a clamp no-op.
        let minutes = parseMinutes(minutesItem?.value)

        switch components.host {
        case "start":
            return hasMinutes ? .start(minutes: minutes) : .startIndefinite
        case "stop":
            return .stop
        case "toggle":
            return .toggle
        case "extend":
            return .extend(minutes: minutes)
        default:
            return nil
        }
    }

    /// A raw minutes query value → an `Int` (absent or non-numeric → 0, a clamp no-op).
    private static func parseMinutes(_ value: String?) -> Int {
        guard let value else {
            return 0
        }
        return Int(value) ?? 0
    }

    /// The clamped effect of this route.
    var effect: RouteEffect {
        switch self {
        case .startIndefinite:
            return .activateIndefinite
        case .start(let minutes):
            guard let seconds = Duration.minutesToSeconds(minutes) else {
                return .none
            }
            return .activateTimed(seconds: seconds)
        case .stop:
            return .stop
        case .toggle:
            return .toggle
        case .extend(let minutes):
            guard let seconds = Duration.minutesToSeconds(minutes) else {
                return .none
            }
            return .extend(seconds: seconds)
        }
    }
}
