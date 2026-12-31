import AppKit
import StarboardKit
import SwiftUI

@MainActor
final class StatusItemController: NSObject {
    private let item: NSStatusItem
    private let popover = NSPopover()
    private let session: AppSession
    private let openSettings: () -> Void
    private let quit: () -> Void

    init(
        session: AppSession,
        openSettings: @escaping () -> Void,
        quit: @escaping () -> Void
    ) {
        self.session = session
        self.openSettings = openSettings
        self.quit = quit
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        item.autosaveName = "starbar.status"
        if let button = item.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.imagePosition = .imageLeading
            button.sendAction(on: [.leftMouseUp])
        }

        popover.behavior = .transient
        popover.animates = false
        popover.contentSize = NSSize(width: 400, height: 640)
        reload()
        observeSession()
    }

    func reload() {
        updateButton()
        popover.contentViewController = NSHostingController(
            rootView: PopoverView(
                session: session,
                openSettings: openSettings,
                quit: quit
            )
        )
    }

    func closePopover() {
        popover.performClose(nil)
    }

    func showPopover() {
        guard let button = item.button else { return }
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = item.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func observeSession() {
        withObservationTracking {
            _ = session.unreadCount
            _ = session.summary
            _ = session.analyticsOverview
            _ = session.settings.menuBarMetric
            _ = session.lastError
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.updateButton()
                self?.observeSession()
            }
        }
    }

    private func updateButton() {
        guard let button = item.button else { return }
        let image = NSImage(systemSymbolName: "star.fill", accessibilityDescription: String(localized: "Starbar"))
        image?.isTemplate = true
        button.image = image

        var parts: [String] = []
        if session.unreadCount > 0 {
            parts.append("\(session.unreadCount)")
        }
        if let metric = session.menuBarMetricText() {
            parts.append(metric)
        }
        button.title = parts.joined(separator: " ")
        button.imagePosition = parts.isEmpty ? .imageOnly : .imageLeading

        var label = String(localized: "Starbar")
        if session.unreadCount > 0 {
            label += ", " + String(localized: "\(session.unreadCount) unread reviews")
        } else {
            label += ", " + String(localized: "no unread reviews")
        }
        if session.isDemo {
            label += ", " + String(localized: "Demo")
        }
        button.setAccessibilityLabel(label)
        button.toolTip = label
    }
}
