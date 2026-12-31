import AppKit
import StarboardKit
import SwiftUI

struct SettingsView: View {
    @Bindable var session: AppSession
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section(String(localized: "Menu bar")) {
                Picker(String(localized: "Optional metric"), selection: $settings.menuBarMetric) {
                    ForEach(MenuBarMetric.allCases) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
                Text("The unread count stays visible. Proceeds appear in the menu bar only if you choose them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if session.isDemo {
                Section(String(localized: "Demo")) {
                    Picker(String(localized: "Scenario"), selection: scenarioBinding) {
                        Text("Healthy").tag(DemoScenario.healthy)
                        Text("Empty").tag(DemoScenario.empty)
                        Text("Delayed reports").tag(DemoScenario.delayed)
                        Text("Offline").tag(DemoScenario.offline)
                        Text("Reviews only").tag(DemoScenario.permissionLimited)
                    }
                    Button(String(localized: "Reset demo")) {
                        Task { await session.resetDemo() }
                    }
                    Text("Demo uses invented apps and never contacts Apple, Keychain or notifications.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Section(String(localized: "Account")) {
                Text("App Store Connect is not connected. This build can run the offline demo without keys.")
                    .foregroundStyle(.secondary)
                Text("Relaunch with --demo to explore invented data.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            Section {
                Button(String(localized: "Quit Starbar")) {
                    NSApp.terminate(nil)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
    }

    private var scenarioBinding: Binding<DemoScenario> {
        Binding(
            get: { settings.demoScenario },
            set: { scenario in
                Task { await session.applyScenario(scenario) }
            }
        )
    }
}

@MainActor
final class SettingsWindowController {
    private let window: NSWindow

    init(session: AppSession) {
        let view = SettingsView(session: session, settings: session.settings)
        window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = String(localized: "Starbar Settings")
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 460, height: 480))
    }

    func show() {
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
