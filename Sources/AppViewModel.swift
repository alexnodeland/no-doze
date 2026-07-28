// AppViewModel.swift
// VIEW bridge (excluded from the coverage gate): a @MainActor ObservableObject
// that adapts the SessionController + ports to SwiftUI, wires the power observer,
// and exposes intent methods. All decisions live in the covered core.

import AppKit
import Combine
import SwiftUI

@MainActor
final class AppViewModel: ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var isTimed = false
    @Published private(set) var remainingSeconds = 0
    @Published private(set) var updateState: UpdatePhase = .idle
    /// Set when a `caffeinate` spawn fails start-confirmation (ADR 0013), so the UI
    /// can say so instead of silently staying idle. Cleared on the next intent.
    @Published private(set) var startFailed = false
    @Published var launchAtLogin = false
    @Published var appearance: Appearance
    @Published var presetMinutes: [Int]

    let settings: Settings
    private let controller: SessionController
    private let loginItem: LoginItemControlling
    private let powerObserver: SystemPowerObserving
    private let releaseChecker: ReleaseChecking
    private let notifier: Notifying
    private let installer: UpdateInstalling
    private let hotkeyManager: HotkeyManager
    private let appMonitor: AppMonitor
    private let displayMonitor: DisplayMonitor

    private let triggers = TriggerCoordinator()
    private var runningApps: Set<String> = []
    private var externalDisplayConnected = false
    private var currentDemand = false
    private var didPerformLaunch = false
    private var updateTimer: Timer?

    init(
        controller: SessionController,
        settings: Settings,
        loginItem: LoginItemControlling,
        powerObserver: SystemPowerObserving,
        releaseChecker: ReleaseChecking,
        notifier: Notifying,
        installer: UpdateInstalling,
        hotkeyManager: HotkeyManager,
        appMonitor: AppMonitor,
        displayMonitor: DisplayMonitor
    ) {
        self.controller = controller
        self.settings = settings
        self.loginItem = loginItem
        self.powerObserver = powerObserver
        self.releaseChecker = releaseChecker
        self.notifier = notifier
        self.installer = installer
        self.hotkeyManager = hotkeyManager
        self.appMonitor = appMonitor
        self.displayMonitor = displayMonitor
        self.launchAtLogin = LoginItemStatus.resolve(loginItem.rawStatus).isEnabled
        self.appearance = settings.appearance
        self.presetMinutes = settings.presetMinutes

        controller.onStateChange = { [weak self] state in self?.render(state) }
        controller.onRemaining = { [weak self] seconds in self?.remainingSeconds = seconds }
        controller.onError = { [weak self] in
            self?.startFailed = true
            self?.remainingSeconds = 0
        }
        // A session that ends on its own (expiry, or the child dying) leaves any
        // still-standing automatic trigger unserved, so re-offer it the session.
        // Deferred by one turn because `.fireEnded` is applied before the state
        // commit that clears `isActive`.
        controller.onSessionEnded = { [weak self] _ in
            Task { @MainActor in self?.evaluateTriggers() }
        }

        powerObserver.onWillSleep = { [weak self] in self?.controller.handle(.willSleep) }
        powerObserver.onDidWake = { [weak self] in self?.controller.handle(.didWake) }
        powerObserver.onLowPower = { [weak self] snapshot in self?.controller.handle(.lowPower(snapshot)) }
        powerObserver.start()
    }

    /// Wire and start everything that should run once the app is up: hotkey,
    /// app/display monitors, restore-last-session, and the auto update check.
    func performLaunchActions() {
        if didPerformLaunch {
            return
        }
        didPerformLaunch = true

        hotkeyManager.onPressed = { [weak self] in self?.toggle() }
        if settings.globalHotkeyEnabled {
            hotkeyManager.register(.default)
        }

        appMonitor.onChange = { [weak self] running in
            self?.runningApps = running
            self?.evaluateTriggers()
        }
        displayMonitor.onChange = { [weak self] connected in
            self?.externalDisplayConnected = connected
            self?.evaluateTriggers()
        }
        appMonitor.start()
        displayMonitor.start()

        if settings.restoreLastSession, let mode = settings.lastSession {
            triggers.manualActivated()
            controller.handle(.activate(mode))
        }

        maybeAutoCheckForUpdates()
        updateTimer = Timer.scheduledTimer(withTimeInterval: UpdateSchedule.dailyInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.maybeAutoCheckForUpdates() }
        }
    }

    private func evaluateTriggers() {
        let demand = TriggerPolicy.shouldHoldAwake(
            TriggerConditions(
                watchedApps: Set(settings.triggerApps),
                runningApps: runningApps,
                triggerOnExternalDisplay: settings.triggerOnExternalDisplay,
                externalDisplayConnected: externalDisplayConnected
            )
        )
        currentDemand = demand
        switch triggers.demandChanged(demand: demand, isActive: isActive) {
        case .activate: controller.handle(.activate(.indefinite))
        case .deactivate: controller.handle(.deactivate)
        case .none: break
        }
    }

    private func render(_ state: AwakeState) {
        switch state {
        case .idle:
            isActive = false
            isTimed = false
            remainingSeconds = 0
        case .awakeIndefinite:
            isActive = true
            isTimed = false
        case .awakeUntil:
            isActive = true
            isTimed = true
        }
    }

    // MARK: - Menu bar presentation

    var menuSymbol: String { isActive ? "cup.and.saucer.fill" : "cup.and.saucer" }
    var menuText: String? {
        guard isActive, isTimed else { return nil }
        return DurationFormatter.coarseRemainingLabel(remainingSeconds)
    }
    var countdownClock: String { DurationFormatter.secondsToClock(remainingSeconds) }

    // MARK: - Intents

    /// The trigger bookkeeping is settled *before* the controller runs: ending a
    /// session synchronously re-evaluates triggers, which would otherwise see stale
    /// state and immediately re-activate what the user just turned off.
    func toggle() {
        if isActive {
            triggers.manualDeactivated(demand: currentDemand)
        } else {
            recordManualActivation(.indefinite)
        }
        controller.handle(.toggle)
    }

    func activateIndefinite() {
        recordManualActivation(.indefinite)
        controller.handle(.activate(.indefinite))
    }

    func activateCustom(minutes: Int) {
        guard let seconds = Duration.minutesToSeconds(minutes) else { return }
        remainingSeconds = seconds
        recordManualActivation(.timed(seconds: seconds))
        controller.handle(.activate(.timed(seconds: seconds)))
    }

    func extend(minutes: Int) {
        guard let seconds = Duration.minutesToSeconds(minutes) else { return }
        controller.handle(.extend(seconds: seconds))
    }

    func stop() {
        triggers.manualDeactivated(demand: currentDemand)
        controller.handle(.deactivate)
    }

    func quit() {
        controller.handle(.quit)
        NSApplication.shared.terminate(nil)
    }

    func apply(route effect: RouteEffect) {
        switch effect {
        case .none: break
        case .activateTimed(let seconds):
            recordManualActivation(.timed(seconds: seconds))
            controller.handle(.activate(.timed(seconds: seconds)))
        case .activateIndefinite:
            recordManualActivation(.indefinite)
            controller.handle(.activate(.indefinite))
        case .stop: stop()
        case .toggle: toggle()
        case .extend(let seconds): controller.handle(.extend(seconds: seconds))
        }
    }

    private func recordManualActivation(_ mode: AwakeMode) {
        startFailed = false
        triggers.manualActivated()
        settings.lastSession = mode
    }

    /// Re-apply the hotkey registration after the setting changes.
    func updateHotkeyRegistration() {
        if settings.globalHotkeyEnabled {
            hotkeyManager.register(.default)
        } else {
            hotkeyManager.unregister()
        }
    }

    var hotkeyDisplay: String { Hotkey.default.displayString }

    // MARK: - Settings-facing

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLogin = LoginItemCoordinator.apply(enabled: enabled, to: loginItem).isEnabled
    }

    func setAppearance(_ newValue: Appearance) {
        appearance = newValue
        settings.appearance = newValue
    }

    func setPresetMinutes(_ values: [Int]) {
        settings.presetMinutes = values
        presetMinutes = settings.presetMinutes
    }

    var preferredColorScheme: ColorScheme? {
        switch appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    private var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    /// Run an automatic check only if enabled and a check is due (daily).
    func maybeAutoCheckForUpdates() {
        guard settings.autoCheckUpdates,
            UpdateSchedule.isCheckDue(lastCheck: settings.lastUpdateCheck, now: Date())
        else {
            return
        }
        checkForUpdates()
    }

    func checkForUpdates() {
        updateState = .checking
        settings.lastUpdateCheck = Date()
        let current = currentVersion
        Task { [weak self] in
            guard let self else { return }
            do {
                let release = try await self.releaseChecker.fetchLatest()
                let info = UpdateCheck.pickUpdate(current: current, release: release)
                await MainActor.run { self.handleCheckResult(info) }
            } catch {
                await MainActor.run { self.updateState = .failed("Couldn’t reach GitHub.") }
            }
        }
    }

    private func handleCheckResult(_ info: UpdateCheck.UpdateInfo) {
        guard info.isAvailable, let url = info.downloadURL else {
            updateState = .upToDate
            return
        }
        updateState = .available(version: info.version, url: url)
        notifier.notifyUpdateAvailable(version: info.version)
        if settings.autoInstallUpdates {
            installUpdate(from: url)
        }
    }

    /// Install the currently-available update (no-op if none).
    func installLatestUpdate() {
        if case .available(_, let url) = updateState {
            installUpdate(from: url)
        }
    }

    private func installUpdate(from url: String) {
        updateState = .installing
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.installer.downloadAndInstall(from: url)
            } catch {
                await MainActor.run { self.updateState = .failed("Update download failed.") }
            }
        }
    }
}

/// The update UI state (view-only; the decision logic is the covered UpdateCheck/UpdateSchedule).
enum UpdatePhase: Equatable {
    case idle
    case checking
    case upToDate
    case available(version: String, url: String)
    case installing
    case failed(String)
}
