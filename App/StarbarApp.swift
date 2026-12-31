import AppKit
import SwiftUI

@main
struct StarbarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            if let session = appDelegate.session {
                SettingsView(session: session, settings: session.settings)
            } else {
                Text("Starbar")
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var session: AppSession?
    private var statusItem: StatusItemController?
    private var welcome: WelcomeWindowController?
    private var settingsWindow: SettingsWindowController?
    private var inspectionWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let arguments = CommandLine.arguments
        if let directory = PreviewRenderer.outputDirectory(from: arguments) {
            Task {
                await PreviewRenderer.run(to: directory)
                NSApp.terminate(nil)
            }
            return
        }
        if arguments.contains("--demo") {
            start(mode: .demo)
            return
        }

        let liveDefaults = UserDefaults.standard
        if liveDefaults.bool(forKey: "useDemoMode") {
            start(mode: .demo)
            return
        }

        if liveDefaults.bool(forKey: "hasCompletedWelcome") {
            start(mode: .live)
        } else {
            let welcome = WelcomeWindowController()
            welcome.onTryDemo = { [weak self] in
                liveDefaults.set(true, forKey: "useDemoMode")
                liveDefaults.set(true, forKey: "hasCompletedWelcome")
                self?.welcome?.close()
                self?.start(mode: .demo)
            }
            welcome.onContinueWithoutAccount = { [weak self] in
                liveDefaults.set(true, forKey: "hasCompletedWelcome")
                self?.welcome?.close()
                self?.start(mode: .live)
            }
            welcome.show()
            self.welcome = welcome
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func showSettings() {
        guard let session else { return }
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(session: session)
        }
        statusItem?.closePopover()
        settingsWindow?.show()
    }

    func showAnalytics() {
        session?.setPopoverTab(.analytics)
        statusItem?.showPopover()
    }

    func quit() {
        NSApp.terminate(nil)
    }

    /// Keeps the same popover content in a regular window so keyboard and VoiceOver can be checked.
    private func showInspectionWindow(session: AppSession) {
        let view = PopoverView(
            session: session,
            openSettings: { [weak self] in self?.showSettings() },
            quit: { [weak self] in self?.quit() }
        )
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = "Starbar Demo"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 400, height: 680))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        inspectionWindow = window
    }

    private func start(mode: LaunchMode) {
        let defaults: UserDefaults
        if mode.isDemo {
            defaults = UserDefaults(suiteName: "com.3tonua.starbar.demo") ?? .standard
        } else {
            defaults = .standard
        }
        let settings = AppSettings(defaults: defaults)
        let session = AppSession(mode: mode, settings: settings)
        self.session = session
        if !mode.isDemo {
            Updater.shared.start()
        }
        let statusItem = StatusItemController(session: session, openSettings: { [weak self] in
            self?.showSettings()
        }, quit: { [weak self] in
            self?.quit()
        })
        self.statusItem = statusItem
        Task {
            await session.start()
            statusItem.reload()
            if CommandLine.arguments.contains("--show-popover") {
                statusItem.showPopover()
                showInspectionWindow(session: session)
            }
            if CommandLine.arguments.contains("--show-settings") {
                showSettings()
            }
            if CommandLine.arguments.contains("--show-analytics") {
                session.setPopoverTab(.analytics)
                statusItem.showPopover()
                showInspectionWindow(session: session)
            }
        }
    }
}
