import Foundation

extension DemoCatalog {
    public static func analyticsSnapshot(scenario: DemoScenario) -> AnalyticsSnapshot {
        let through = scenario == .delayed ? healthyDataThrough.adding(days: -3) : healthyDataThrough
        let facts: [AnalyticsFact]
        switch scenario {
        case .empty:
            facts = []
        case .permissionLimited:
            facts = []
        default:
            facts = analyticsFacts(through: through)
        }
        return AnalyticsSnapshot(
            accountID: accountID,
            facts: facts,
            dataThrough: facts.isEmpty ? nil : through,
            fetchedAt: clock.now,
            source: .demo,
            access: scenario == .permissionLimited ? .permissionDenied : .demo
        )
    }

    public static func analyticsFacts(through: CalendarDay) -> [AnalyticsFact] {
        let start = through.adding(days: -59)
        let territories = ["US", "GB", "DE", "JP"]
        let sources = ["App Store search", "App Store browse", "App referrer", "Web referrer"]
        var facts: [AnalyticsFact] = []
        for (offset, day) in DateRange(start: start, end: through).days.enumerated() {
            for (appIndex, app) in apps.enumerated() {
                for (territoryIndex, territory) in territories.enumerated() {
                    let source = sources[(offset + territoryIndex + appIndex) % sources.count]
                    let impressions = 80 + (offset % 9) * 7 + territoryIndex * 11 + appIndex * 13
                    let views = 12 + (offset % 5) + territoryIndex + appIndex
                    let downloads = max(0, 2 + ((offset + territoryIndex) % 4) - appIndex)
                    facts.append(
                        AnalyticsFact(
                            appID: app.id,
                            day: day,
                            territory: territory,
                            source: source,
                            impressions: impressions,
                            productPageViews: views,
                            taps: views + 3,
                            firstTimeDownloads: downloads,
                            redownloads: (offset + territoryIndex) % 3,
                            updates: 1 + (offset % 2)
                        )
                    )
                }
            }
        }
        return facts
    }
}
