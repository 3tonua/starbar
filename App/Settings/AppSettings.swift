import Foundation
import StarboardKit
import Observation

enum PopoverTab: String, CaseIterable, Identifiable {
    case analytics
    case reviews

    var id: String { rawValue }
}

enum MenuBarMetric: String, CaseIterable, Identifiable {
    case none
    case firstTimeDownloads
    case estimatedProceeds
    case impressions
    case productPageViews
    case conversionRate
    case analyticsFirstTimeDownloads
    case redownloads
    case updates
    case taps

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: String(localized: "Unread count only")
        case .firstTimeDownloads: String(localized: "First-time downloads")
        case .estimatedProceeds: String(localized: "Estimated proceeds")
        case .impressions: String(localized: "Impressions")
        case .productPageViews: String(localized: "Product page views")
        case .conversionRate: String(localized: "Conversion rate")
        case .analyticsFirstTimeDownloads: String(localized: "Analytics first-time downloads")
        case .redownloads: String(localized: "Redownloads")
        case .updates: String(localized: "Updates")
        case .taps: String(localized: "Taps")
        }
    }

    var analyticsMetric: AnalyticsMetric? {
        switch self {
        case .impressions: .impressions
        case .productPageViews: .productPageViews
        case .conversionRate: .conversionRate
        case .analyticsFirstTimeDownloads: .firstTimeDownloads
        case .redownloads: .redownloads
        case .updates: .updates
        case .taps: .taps
        case .none, .firstTimeDownloads, .estimatedProceeds: nil
        }
    }

    static func fromAnalytics(_ metric: AnalyticsMetric) -> MenuBarMetric {
        switch metric {
        case .impressions: .impressions
        case .productPageViews: .productPageViews
        case .conversionRate: .conversionRate
        case .firstTimeDownloads: .analyticsFirstTimeDownloads
        case .redownloads: .redownloads
        case .updates: .updates
        case .taps: .taps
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

    var analyticsPeriod: AnalyticsPeriod {
        didSet { defaults.set(analyticsPeriod.rawValue, forKey: Keys.analyticsPeriod) }
    }

    var analyticsMetric: AnalyticsMetric {
        didSet { defaults.set(analyticsMetric.rawValue, forKey: Keys.analyticsMetric) }
    }

    var analyticsBreakdown: AnalyticsBreakdown {
        didSet { defaults.set(analyticsBreakdown.rawValue, forKey: Keys.analyticsBreakdown) }
    }

    var analyticsTerritory: String? {
        didSet { defaults.set(analyticsTerritory, forKey: Keys.analyticsTerritory) }
    }

    var analyticsSource: String? {
        didSet { defaults.set(analyticsSource, forKey: Keys.analyticsSource) }
    }

    var popoverTab: PopoverTab {
        didSet { defaults.set(popoverTab.rawValue, forKey: Keys.popoverTab) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        menuBarMetric = defaults.string(forKey: Keys.menuBarMetric).flatMap(MenuBarMetric.init(rawValue:)) ?? .firstTimeDownloads
        selectedPeriod = defaults.string(forKey: Keys.selectedPeriod).flatMap(MetricPeriod.init(rawValue:)) ?? .last7Days
        selectedMetric = defaults.string(forKey: Keys.selectedMetric).flatMap(MetricKind.init(rawValue:)) ?? .firstTimeDownloads
        selectedAppID = defaults.string(forKey: Keys.selectedAppID)
        reviewFilter = defaults.string(forKey: Keys.reviewFilter).flatMap(ReviewFilter.init(rawValue:)) ?? .all
        demoScenario = defaults.string(forKey: Keys.demoScenario).flatMap(DemoScenario.init(rawValue:)) ?? .healthy
        hasCompletedWelcome = defaults.bool(forKey: Keys.hasCompletedWelcome)
        notificationsEnabled = defaults.bool(forKey: Keys.notificationsEnabled)
        notifyLowRatingsOnly = defaults.bool(forKey: Keys.notifyLowRatingsOnly)
        analyticsPeriod = defaults.string(forKey: Keys.analyticsPeriod).flatMap(AnalyticsPeriod.init(rawValue:)) ?? .last30Days
        analyticsMetric = defaults.string(forKey: Keys.analyticsMetric).flatMap(AnalyticsMetric.init(rawValue:)) ?? .impressions
        analyticsBreakdown = defaults.string(forKey: Keys.analyticsBreakdown).flatMap(AnalyticsBreakdown.init(rawValue:)) ?? .date
        analyticsTerritory = defaults.string(forKey: Keys.analyticsTerritory)
        analyticsSource = defaults.string(forKey: Keys.analyticsSource)
        popoverTab = defaults.string(forKey: Keys.popoverTab).flatMap(PopoverTab.init(rawValue:)) ?? .analytics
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
        static let analyticsPeriod = "analyticsPeriod"
        static let analyticsMetric = "analyticsMetric"
        static let analyticsBreakdown = "analyticsBreakdown"
        static let analyticsTerritory = "analyticsTerritory"
        static let analyticsSource = "analyticsSource"
        static let popoverTab = "popoverTab"
    }
}
