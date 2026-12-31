import AppKit
import StarboardKit
import SwiftUI

/// Offscreen demo captures for README and appearance checks.
/// `Starbar --render-preview <dir>` writes popover and settings PNGs, then quits.
@MainActor
enum PreviewRenderer {
    static func outputDirectory(from arguments: [String]) -> URL? {
        guard let index = arguments.firstIndex(of: "--render-preview"), index + 1 < arguments.count else {
            return nil
        }
        return URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
    }

    static func run(to directory: URL) async {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let defaults = UserDefaults(suiteName: "com.3tonua.starbar.preview")!
            defaults.removePersistentDomain(forName: "com.3tonua.starbar.preview")
            let settings = AppSettings(defaults: defaults)
            try? FileManager.default.removeItem(at: LaunchMode.demo.storageDirectory)
            let session = AppSession(mode: .demo, settings: settings)
            await session.start()

            session.setPopoverTab(.analytics)
            try write(
                PopoverView(session: session, openSettings: {}, quit: {}),
                appearance: .aqua,
                to: directory.appendingPathComponent("popover-light.png")
            )
            try write(
                PopoverView(session: session, openSettings: {}, quit: {}),
                appearance: .darkAqua,
                to: directory.appendingPathComponent("popover-dark.png")
            )
            session.setPopoverTab(.reviews)
            try write(
                PopoverView(session: session, openSettings: {}, quit: {}),
                appearance: .aqua,
                to: directory.appendingPathComponent("popover-reviews-light.png")
            )
            try write(
                PopoverView(session: session, openSettings: {}, quit: {}),
                appearance: .darkAqua,
                to: directory.appendingPathComponent("popover-reviews-dark.png")
            )
            session.setPopoverTab(.analytics)
            try write(
                SettingsView(session: session, settings: settings),
                appearance: .aqua,
                to: directory.appendingPathComponent("settings-light.png")
            )
            try write(
                SettingsView(session: session, settings: settings),
                appearance: .darkAqua,
                to: directory.appendingPathComponent("settings-dark.png")
            )
            let liveDefaults = UserDefaults(suiteName: "com.3tonua.starbar.preview.live")!
            liveDefaults.removePersistentDomain(forName: "com.3tonua.starbar.preview.live")
            let liveSettings = AppSettings(defaults: liveDefaults)
            let live = AppSession(mode: .live, settings: liveSettings, loadLiveCredentials: false)
            try write(
                SettingsView(session: live, settings: liveSettings, previewOnly: true),
                appearance: .aqua,
                to: directory.appendingPathComponent("settings-connect-light.png")
            )
            try write(
                SettingsView(session: live, settings: liveSettings, previewOnly: true),
                appearance: .darkAqua,
                to: directory.appendingPathComponent("settings-connect-dark.png")
            )
            live.setPopoverTab(.analytics)
            live.applyPreviewAnalyticsAccess(.missingRequest)
            try write(
                PopoverView(session: live, openSettings: {}, quit: {}),
                appearance: .aqua,
                to: directory.appendingPathComponent("analytics-request-light.png")
            )
            try write(
                PopoverView(session: live, openSettings: {}, quit: {}),
                appearance: .darkAqua,
                to: directory.appendingPathComponent("analytics-request-dark.png")
            )
            live.applyPreviewAnalyticsAccess(.awaitingReports)
            try write(
                PopoverView(session: live, openSettings: {}, quit: {}),
                appearance: .aqua,
                to: directory.appendingPathComponent("analytics-awaiting-light.png")
            )
            try write(
                PopoverView(session: live, openSettings: {}, quit: {}),
                appearance: .darkAqua,
                to: directory.appendingPathComponent("analytics-awaiting-dark.png")
            )
            print("Rendered previews to \(directory.path)")
        } catch {
            FileHandle.standardError.write(Data("render-preview failed: \(error)\n".utf8))
        }
    }

    private static func write<V: View>(_ view: V, appearance: NSAppearance.Name, to url: URL) throws {
        let hosting = NSHostingView(rootView: view)
        hosting.appearance = NSAppearance(named: appearance)
        hosting.frame.size = hosting.fittingSize
        hosting.layoutSubtreeIfNeeded()
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url)
        print("\(url.lastPathComponent): \(Int(hosting.frame.width)) × \(Int(hosting.frame.height)) pt")
    }
}
