import Foundation
import StarboardKit
import Observation

enum MenuBarMetric: String, CaseIterable, Identifiable {
    case none
    case firstTimeDownloads
    case estimatedProceeds

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: String(localized: "Unread count only")
        case .firstTimeDownloads: String(localized: "First-time downloads")
        case .estimatedProceeds: String(localized: "Estimated proceeds")
        }
    }
}

@MainActor
@Observable
final class AppSettings {
    var menuBarMetric: MenuBarMetric {
        didSet { defaults.set(menuBarMetric.rawValue, forKey: Keys.menuBarMetric) }
    }

    var selectedPeriod: MetricPeriod {
        didSet { defaults.set(selectedPeriod.rawValue, forKey: Keys.selectedPeriod) }
    }

    var selectedMetric: MetricKind {
        didSet { defaults.set(selectedMetric.rawValue, forKey: Keys.selectedMetric) }
    }

    var selectedAppID: String? {
        didSet { defaults.set(selectedAppID, forKey: Keys.selectedAppID) }
    }

    var reviewFilter: ReviewFilter {
        didSet { defaults.set(reviewFilter.rawValue, forKey: Keys.reviewFilter) }
    }

    var demoScenario: DemoScenario {
        didSet { defaults.set(demoScenario.rawValue, forKey: Keys.demoScenario) }
    }

    var hasCompletedWelcome: Bool {
        didSet { defaults.set(hasCompletedWelcome, forKey: Keys.hasCompletedWelcome) }
    }

    var notificationsEnabled: Bool {
        didSet { defaults.set(notificationsEnabled, forKey: Keys.notificationsEnabled) }
    }

    var notifyLowRatingsOnly: Bool {
        didSet { defaults.set(notifyLowRatingsOnly, forKey: Keys.notifyLowRatingsOnly) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        menuBarMetric = defaults.string(forKey: Keys.menuBarMetric).flatMap(MenuBarMetric.init(rawValue:)) ?? .none
        selectedPeriod = defaults.string(forKey: Keys.selectedPeriod).flatMap(MetricPeriod.init(rawValue:)) ?? .last7Days
        selectedMetric = defaults.string(forKey: Keys.selectedMetric).flatMap(MetricKind.init(rawValue:)) ?? .firstTimeDownloads
        selectedAppID = defaults.string(forKey: Keys.selectedAppID)
        reviewFilter = defaults.string(forKey: Keys.reviewFilter).flatMap(ReviewFilter.init(rawValue:)) ?? .all
        demoScenario = defaults.string(forKey: Keys.demoScenario).flatMap(DemoScenario.init(rawValue:)) ?? .healthy
        hasCompletedWelcome = defaults.bool(forKey: Keys.hasCompletedWelcome)
        notificationsEnabled = defaults.bool(forKey: Keys.notificationsEnabled)
        notifyLowRatingsOnly = defaults.bool(forKey: Keys.notifyLowRatingsOnly)
    }

    var selection: AppSelection {
        if let selectedAppID, !selectedAppID.isEmpty {
            return .app(AppID(selectedAppID))
        }
        return .all
    }

    func select(_ selection: AppSelection) {
        switch selection {
        case .all:
            selectedAppID = nil
        case .app(let id):
            selectedAppID = id.rawValue
        }
    }

    private enum Keys {
        static let menuBarMetric = "menuBarMetric"
        static let selectedPeriod = "selectedPeriod"
        static let selectedMetric = "selectedMetric"
        static let selectedAppID = "selectedAppID"
        static let reviewFilter = "reviewFilter"
        static let demoScenario = "demoScenario"
        static let hasCompletedWelcome = "hasCompletedWelcome"
        static let notificationsEnabled = "notificationsEnabled"
        static let notifyLowRatingsOnly = "notifyLowRatingsOnly"
    }
}
