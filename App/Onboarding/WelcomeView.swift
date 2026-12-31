import AppKit
import SwiftUI

struct WelcomeView: View {
    var onTryDemo: () -> Void
    var onContinueWithoutAccount: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Welcome to Starbar")
                .font(.title2.weight(.semibold))
            Text("See new App Store reviews and how first-time downloads and proceeds changed, without opening App Store Connect.")
                .foregroundStyle(.secondary)
            Text("Try the offline demo with invented apps. No API key is required.")
            HStack {
                Button(String(localized: "Try Demo")) { onTryDemo() }
                    .keyboardShortcut(.defaultAction)
                Button(String(localized: "Continue without an account")) { onContinueWithoutAccount() }
            }
        }
        .padding(24)
        .frame(width: 420)
    }
}

@MainActor
final class WelcomeWindowController {
    var onTryDemo: (() -> Void)?
    var onContinueWithoutAccount: (() -> Void)?
    private var window: NSWindow?

    func show() {
        let view = WelcomeView(
            onTryDemo: { [weak self] in self?.onTryDemo?() },
            onContinueWithoutAccount: { [weak self] in self?.onContinueWithoutAccount?() }
        )
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = String(localized: "Welcome to Starbar")
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }

    func close() {
        window?.close()
        window = nil
    }
}
