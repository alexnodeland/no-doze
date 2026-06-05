// CaffeinateEngine.swift
// IO-SHIM (excluded from the coverage gate). Spawns /usr/bin/caffeinate as a
// Foundation.Process, keyed by epoch so a spawn-before-kill handoff can briefly
// hold two children. Contains no domain logic — the argv comes pre-built from
// the pure CaffeinateArguments, and ordering/dedup come from the planner.

import Foundation

final class CaffeinateEngine: SleepPreventing {
    private var processes: [UInt64: Process] = [:]
    private var handlers: [UInt64: () -> Void] = [:]

    func start(epoch: UInt64, arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        process.arguments = arguments
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { self?.fireTermination(epoch: epoch) }
        }
        do {
            try process.run()
        } catch {
            return false
        }
        guard process.isRunning else {
            return false
        }
        processes[epoch] = process
        return true
    }

    func stop(epoch: UInt64) {
        guard let process = processes.removeValue(forKey: epoch) else {
            return
        }
        handlers[epoch] = nil
        if process.isRunning {
            process.terminate()
        }
    }

    func setTerminationHandler(epoch: UInt64, _ handler: (() -> Void)?) {
        handlers[epoch] = handler
    }

    private func fireTermination(epoch: UInt64) {
        processes[epoch] = nil
        handlers[epoch]?()
    }
}
