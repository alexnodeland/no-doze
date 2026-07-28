// NoDozeApp.swift
// ENTRY (excluded from the coverage gate): @main, the composition root that wires
// every real shim into the SessionController, the MenuBarExtra + Settings scenes,
// and the AppDelegate (right-click NSMenu via the statusItem KVC key, plus
// nodoze:// URL routing). No domain logic lives here.

import AppKit
import SwiftUI

// MARK: - App Delegate (right-click menu + URL scheme)

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var model: AppViewModel?
    private var statusItem: NSStatusItem?
    private var eventMonitor: Any?

    private lazy var contextMenu: NSMenu = {
        let menu = NSMenu()
        menu.delegate = self
        let settingsItem = NSMenuItem(title: "Settings\u{2026}", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.keyEquivalentModifierMask = .command
        settingsItem.target = self
        menu.addItem(settingsItem)
        let aboutItem = NSMenuItem(title: "About NoDoze", action: #selector(openAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Quit NoDoze", action: #selector(quit), keyEquivalent: "q")
        quitItem.keyEquivalentModifierMask = .command
        quitItem.target = self
        menu.addItem(quitItem)
        return menu
    }()

    @discardableResult
    func resolveStatusItem() -> NSStatusItem? {
        if let statusItem { return statusItem }
        statusItem = NSApp.windows.compactMap { $0.value(forKey: "statusItem") as? NSStatusItem }.first
        return statusItem
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Launch wiring belongs here, not on the popover's `.onAppear`. With
        // `.menuBarExtraStyle(.window)` the content view is built lazily, so
        // `.onAppear` does not fire until the user first *opens* the popover —
        // which left the URL scheme unrouted, the global hotkey unregistered, the
        // app/display trigger monitors unstarted, restore-last-session unhonoured,
        // and the update check unrun, all until the icon happened to be clicked.
        model = AppComposition.model
        AppComposition.model.performLaunchActions()

        resolveStatusItem()
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { [weak self] event in
            guard let self,
                let button = self.resolveStatusItem()?.button,
                event.window == button.window
            else {
                return event
            }
            self.showContextMenu()
            return nil
        }
    }

    private func showContextMenu() {
        statusItem?.menu = contextMenu
        statusItem?.button?.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) {
        statusItem?.menu = nil
    }

    @objc private func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }

    @objc private func openAbout() {
        if let url = URL(string: "https://github.com/alexnodeland/no-doze") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quit() {
        model?.quit()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let route = AwakeRoute.parse(url) else { continue }
            model?.apply(route: route.effect)
        }
    }
}

// MARK: - Composition root

/// Builds the object graph once, reachable from both the `App` and the delegate.
///
/// The two entry points need the *same* view model, and neither can hand it to the
/// other: `@NSApplicationDelegateAdaptor` is not available during `App.init`, and
/// the delegate cannot reach into an `@StateObject`. Resolving that through a shared
/// root is what lets launch wiring happen at launch — see `AppDelegate`.
@MainActor
enum AppComposition {
    static let model: AppViewModel = {
        let settings = Settings(store: UserDefaultsStore())
        let scheduler = TimerScheduler()
        let notifier = Notifier()
        notifier.requestAuthorization()
        let controller = SessionController(
            engine: CaffeinateEngine(),
            clock: SystemMonotonicClock(),
            scheduler: scheduler,
            pidProvider: SystemPIDProvider(),
            notifier: notifier,
            settings: settings
        )
        return AppViewModel(
            coordinator: SessionCoordinator(controller: controller, settings: settings, scheduler: scheduler),
            settings: settings,
            loginItem: LoginItem(),
            powerObserver: PowerObserver(),
            releaseChecker: ReleaseChecker(),
            notifier: notifier,
            installer: UpdateInstaller(),
            hotkeyManager: HotkeyManager(),
            appMonitor: AppMonitor(),
            displayMonitor: DisplayMonitor()
        )
    }()
}

// MARK: - App entry point

@main
struct NoDozeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppComposition.model

    var body: some Scene {
        MenuBarExtra {
            PopoverView(model: model)
                .preferredColorScheme(model.preferredColorScheme)
        } label: {
            MenuBarLabelView(model: model)
        }
        .menuBarExtraStyle(.window)

        // `SwiftUI.Settings` is qualified to disambiguate from our `Settings` model type.
        SwiftUI.Settings {
            SettingsView(model: model)
                .preferredColorScheme(model.preferredColorScheme)
        }
    }
}
