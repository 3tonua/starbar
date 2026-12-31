import AppKit
import StarboardKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Bindable var session: AppSession
    @Bindable var settings: AppSettings
    @State private var keyID = ""
    @State private var issuerID = ""
    @State private var vendorNumber = ""
    @State private var privateKeyPEM = ""
    @State private var keyFileName = ""
    @State private var isIndividual = false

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
                accountSection
                notificationSection
            }

            Section {
                Button(String(localized: "Quit Starbar")) {
                    NSApp.terminate(nil)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
    }

    private var accountSection: some View {
        Section(String(localized: "App Store Connect")) {
            if session.isConnected {
                Text("Connected with Key ID \(session.connectedKeyID ?? "").")
                Text(accessSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(String(localized: "Disconnect and clear account data")) {
                    Task { await session.disconnect() }
                }
            } else {
                Text("Choose the .p8 key you created in App Store Connect. Starbar stores it in Keychain and never asks for an Apple ID password.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle(String(localized: "Individual API key"), isOn: $isIndividual)
                TextField(String(localized: "Key ID"), text: $keyID)
                if !isIndividual {
                    TextField(String(localized: "Issuer ID"), text: $issuerID)
                }
                TextField(String(localized: "Vendor Number (sales only)"), text: $vendorNumber)
                HStack {
                    Button(String(localized: "Choose .p8 key")) { chooseKeyFile() }
                    Text(keyFileName.isEmpty ? String(localized: "No key selected") : keyFileName)
                        .foregroundStyle(.secondary)
                }
                Button(String(localized: "Connect")) {
                    Task {
                        await session.connect(
                            keyID: keyID,
                            issuerID: issuerID,
                            privateKeyPEM: privateKeyPEM,
                            vendorNumber: vendorNumber,
                            isIndividual: isIndividual
                        )
                    }
                }
                .disabled(session.isRefreshing)
                if let error = session.connectError {
                    Text(error).foregroundStyle(.red)
                }
                Text("Customer Support can read reviews. Sales reports need Sales, Finance, Admin or Account Holder access. Individual keys cannot download sales reports. A missing vendor number leaves reviews available.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var notificationSection: some View {
        Section(String(localized: "Notifications")) {
            Toggle(String(localized: "Notify about new reviews"), isOn: notificationsBinding)
            Toggle(String(localized: "Only ratings of 3 stars or lower"), isOn: $settings.notifyLowRatingsOnly)
                .disabled(!settings.notificationsEnabled)
            Text("The first import stays silent. Later checks can notify you about new reviews.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var accessSummary: String {
        switch (session.reviewsAccess, session.salesAccess) {
        case (_, .missingVendor):
            String(localized: "Reviews can load. Add a Vendor Number to import daily sales reports.")
        case (.permissionDenied, _):
            String(localized: "This key cannot read reviews. Check the App Store Connect role.")
        case (_, .permissionDenied):
            String(localized: "Reviews are available. Sales reports need additional access.")
        default:
            String(localized: "Starbar reads reviews and daily sales reports. It never replies or changes App Store Connect.")
        }
    }

    private var scenarioBinding: Binding<DemoScenario> {
        Binding(
            get: { settings.demoScenario },
            set: { scenario in
                Task { await session.applyScenario(scenario) }
            }
        )
    }

    private var notificationsBinding: Binding<Bool> {
        Binding(
            get: { settings.notificationsEnabled },
            set: { enabled in
                if enabled {
                    Task { await session.enableNotifications() }
                } else {
                    settings.notificationsEnabled = false
                }
            }
        )
    }

    private func chooseKeyFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "p8") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = String(localized: "Choose the App Store Connect .p8 private key.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        privateKeyPEM = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        keyFileName = url.lastPathComponent
    }
}

@MainActor
final class SettingsWindowController {
    private let window: NSWindow

    init(session: AppSession) {
        let view = SettingsView(session: session, settings: session.settings)
        window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = String(localized: "Starbar Settings")
        window.styleMask = [.titled, .closable, .resizable]
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 480, height: 760))
        window.minSize = NSSize(width: 480, height: 420)
    }

    func show() {
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
