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

// MARK: - App entry point

@main
struct NoDozeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model: AppViewModel

    init() {
        let settings = Settings(store: UserDefaultsStore())
        let notifier = Notifier()
        notifier.requestAuthorization()
        let controller = SessionController(
            engine: CaffeinateEngine(),
            clock: SystemMonotonicClock(),
            scheduler: TimerScheduler(),
            pidProvider: SystemPIDProvider(),
            notifier: notifier,
            settings: settings
        )
        let viewModel = AppViewModel(
            coordinator: SessionCoordinator(controller: controller, settings: settings),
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
        _model = StateObject(wrappedValue: viewModel)
    }

    var body: some Scene {
        MenuBarExtra {
            PopoverView(model: model)
                .preferredColorScheme(model.preferredColorScheme)
                .onAppear {
                    appDelegate.model = model
                    model.performLaunchActions()
                }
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
