import Foundation

public enum DemoScenario: String, Sendable, Codable, CaseIterable, Identifiable {
    case healthy
    case empty
    case delayed
    case offline
    case permissionLimited

    public var id: String { rawValue }
}

public enum DemoCatalog {
    public static let accountID = AccountID("demo-account")
    public static let harborNotes = StoreApp(
        id: AppID("demo-harbor-notes"),
        name: "Harbor Notes",
        bundleID: "com.example.harbornotes",
        sku: "harbor-notes"
    )
    public static let tideClock = StoreApp(
        id: AppID("demo-tide-clock"),
        name: "Tide Clock",
        bundleID: "com.example.tideclock",
        sku: "tide-clock"
    )
    public static let apps = [harborNotes, tideClock]

    /// Deterministic "now" for demo launches: 30 Dec 2026, 12:00 Pacific.
    public static let fixedNow: Date = {
        var parts = DateComponents()
        parts.year = 2026
        parts.month = 12
        parts.day = 30
        parts.hour = 12
        parts.minute = 0
        parts.timeZone = ReportingCalendar.timeZone
        return ReportingCalendar.calendar.date(from: parts) ?? Date(timeIntervalSince1970: 1_798_646_400)
    }()

    public static let clock = FixedClock(now: fixedNow)

    /// Last complete reporting day in the healthy demo: yesterday in Pacific Time.
    public static var healthyDataThrough: CalendarDay {
        CalendarDay(fixedNow).adding(days: -1)
    }

    public static func snapshot(scenario: DemoScenario, includeRefreshReview: Bool = false) -> Snapshot {
        let fetchedAt = clock.now
        switch scenario {
        case .empty:
            return Snapshot(
                accountID: accountID,
                apps: apps,
                reviews: [],
                dailyRecords: [],
                dataThrough: nil,
                fetchedAt: fetchedAt,
                source: .demo,
                reviewsAccess: .demo,
                salesAccess: .demo
            )
        case .delayed:
            return makeSnapshot(
                dataThrough: healthyDataThrough.adding(days: -3),
                fetchedAt: fetchedAt,
                includeRefreshReview: includeRefreshReview,
                includeSales: true,
                salesAccess: .demo
            )
        case .permissionLimited:
            return makeSnapshot(
                dataThrough: nil,
                fetchedAt: fetchedAt,
                includeRefreshReview: includeRefreshReview,
                includeSales: false,
                salesAccess: .permissionDenied
            )
        case .healthy, .offline:
            return makeSnapshot(
                dataThrough: healthyDataThrough,
                fetchedAt: fetchedAt,
                includeRefreshReview: includeRefreshReview,
                includeSales: true,
                salesAccess: .demo
            )
        }
    }

    public static func extraReview() -> Review {
        Review(
            id: ReviewID("demo-review-refresh-1"),
            accountID: accountID,
            appID: harborNotes.id,
            rating: 5,
            title: "Offline notebooks finally synced",
            body: "The latest Harbor Notes update kept my field notes available without a connection. Thank you.",
            territory: "CA",
            createdAt: clock.now.addingTimeInterval(-20 * 60),
            updatedAt: clock.now.addingTimeInterval(-20 * 60),
            reviewerNickname: "cedar.reader",
            hasResponse: false
        )
    }

    private static func makeSnapshot(
        dataThrough: CalendarDay?,
        fetchedAt: Date,
        includeRefreshReview: Bool,
        includeSales: Bool,
        salesAccess: AccessState
    ) -> Snapshot {
        var reviews = baseReviews()
        if includeRefreshReview {
            reviews.append(extraReview())
        }
        return Snapshot(
            accountID: accountID,
            apps: apps,
            reviews: ReviewDeduper.deduplicate(reviews),
            dailyRecords: includeSales ? dailyRecords(through: dataThrough ?? healthyDataThrough) : [],
            dataThrough: includeSales ? dataThrough : nil,
            fetchedAt: fetchedAt,
            source: .demo,
            reviewsAccess: .demo,
            salesAccess: salesAccess
        )
    }

    /// 60 reporting days ending on `through`, including measured zeros and refunds.
    public static func dailyRecords(through: CalendarDay) -> [DailyRecord] {
        let start = through.adding(days: -59)
        var records: [DailyRecord] = []
        for (offset, day) in DateRange(start: start, end: through).days.enumerated() {
            records.append(harborRecord(day: day, offset: offset))
            records.append(tideRecord(day: day, offset: offset))
        }
        return records
    }

    private static func harborRecord(day: CalendarDay, offset: Int) -> DailyRecord {
        // Weekends dip; one measured zero; one refund day.
        let weekday = ReportingCalendar.calendar.component(.weekday, from: day.date())
        let weekend = weekday == 1 || weekday == 7
        var downloads = weekend ? 18 + (offset % 5) : 42 + (offset % 11)
        if offset == 55 { downloads = 0 }
        var proceeds = Decimal(downloads) * Decimal(string: "1.40")!
        if offset == 21 {
            proceeds -= Decimal(string: "9.80")! // refund of a previous purchase
        }
        return DailyRecord(
            appID: harborNotes.id,
            day: day,
            firstTimeDownloads: downloads,
            updates: 8 + (offset % 4),
            redownloads: 3 + (offset % 3),
            proceeds: [Money(amount: proceeds, currency: CurrencyCode("USD"))]
        )
    }

    private static func tideRecord(day: CalendarDay, offset: Int) -> DailyRecord {
        let downloads = 9 + (offset % 6)
        let proceeds = Decimal(downloads) * Decimal(string: "0.85")!
        return DailyRecord(
            appID: tideClock.id,
            day: day,
            firstTimeDownloads: downloads,
            updates: 2 + (offset % 2),
            redownloads: 1,
            proceeds: [Money(amount: proceeds, currency: CurrencyCode("EUR"))]
        )
    }

    private static func baseReviews() -> [Review] {
        let calendar = ReportingCalendar.calendar
        func date(daysAgo: Int, hour: Int) -> Date {
            let day = CalendarDay(fixedNow).adding(days: -daysAgo)
            return calendar.date(byAdding: .hour, value: hour, to: day.date()) ?? day.date()
        }

        return [
            Review(
                id: ReviewID("demo-review-1"),
                accountID: accountID,
                appID: harborNotes.id,
                rating: 2,
                title: "Search misses tags",
                body: "I can find notebooks by title, but tag search still skips older notes after the last update.",
                territory: "US",
                createdAt: date(daysAgo: 0, hour: 9),
                updatedAt: date(daysAgo: 0, hour: 9),
                reviewerNickname: "north.pier",
                hasResponse: false
            ),
            Review(
                id: ReviewID("demo-review-2"),
                accountID: accountID,
                appID: tideClock.id,
                rating: 5,
                title: "Clear tide times",
                body: "The harbour chart is easy to read on a bright deck. Please keep the large type option.",
                territory: "GB",
                createdAt: date(daysAgo: 1, hour: 16),
                updatedAt: date(daysAgo: 1, hour: 16),
                reviewerNickname: "salt.line",
                hasResponse: true
            ),
            Review(
                id: ReviewID("demo-review-3"),
                accountID: accountID,
                appID: harborNotes.id,
                rating: 4,
                title: "Good export, slow share sheet",
                body: "PDF export looks right. The share sheet takes a few seconds when a notebook has many sketches.",
                territory: "DE",
                createdAt: date(daysAgo: 2, hour: 11),
                updatedAt: date(daysAgo: 2, hour: 11),
                reviewerNickname: "paper.kite",
                hasResponse: false
            ),
            Review(
                id: ReviewID("demo-review-4"),
                accountID: accountID,
                appID: tideClock.id,
                rating: 1,
                title: "Widget stayed on yesterday",
                body: "The Lock Screen widget did not refresh after midnight. Opening the app corrected the times.",
                territory: "AU",
                createdAt: date(daysAgo: 3, hour: 7),
                updatedAt: date(daysAgo: 3, hour: 7),
                reviewerNickname: "reef.watch",
                hasResponse: false
            ),
            Review(
                id: ReviewID("demo-review-5"),
                accountID: accountID,
                appID: harborNotes.id,
                rating: 5,
                title: "Reliable on a boat",
                body: "Notes stayed available with no signal between islands. Sync caught up at the marina.",
                territory: "NZ",
                createdAt: date(daysAgo: 5, hour: 19),
                updatedAt: date(daysAgo: 5, hour: 19),
                reviewerNickname: "harbour.light",
                hasResponse: true
            ),
            Review(
                id: ReviewID("demo-review-6"),
                accountID: accountID,
                appID: tideClock.id,
                rating: 3,
                title: "Needs more stations",
                body: "Useful for the main harbour. Nearby fishing ports are still missing from the list.",
                territory: "JP",
                createdAt: date(daysAgo: 8, hour: 13),
                updatedAt: date(daysAgo: 8, hour: 13),
                reviewerNickname: "quiet.buoy",
                hasResponse: false
            ),
            Review(
                id: ReviewID("demo-review-7"),
                accountID: accountID,
                appID: harborNotes.id,
                rating: 4,
                title: "Edited after a crash",
                body: "The app recovered my draft. A small delay remains when opening notebooks with audio clips.",
                territory: "FR",
                createdAt: date(daysAgo: 12, hour: 10),
                updatedAt: date(daysAgo: 4, hour: 18),
                reviewerNickname: "ink.well",
                hasResponse: true
            ),
        ]
    }
}

public actor DemoProvider: DataProvider {
    public private(set) var scenario: DemoScenario
    public private(set) var refreshCount = 0
    private var extraReviewAdded = false

    public init(scenario: DemoScenario = .healthy) {
        self.scenario = scenario
    }

    public func setScenario(_ scenario: DemoScenario) {
        self.scenario = scenario
        refreshCount = 0
        extraReviewAdded = false
    }

    public func fetchSnapshot() async throws -> Snapshot {
        refreshCount += 1
        switch scenario {
        case .offline:
            throw StarboardError.offline
        case .healthy:
            // The first refresh after launch simulates one new review, without duplicating it later.
            if refreshCount > 1 {
                extraReviewAdded = true
            }
            return DemoCatalog.snapshot(scenario: .healthy, includeRefreshReview: extraReviewAdded)
        case .empty, .delayed, .permissionLimited:
            return DemoCatalog.snapshot(scenario: scenario)
        }
    }

    public func fetchAnalytics() async throws -> AnalyticsSnapshot {
        if scenario == .offline {
            throw StarboardError.offline
        }
        return DemoCatalog.analyticsSnapshot(scenario: scenario)
    }

    public func requestAnalyticsReports() async throws {}
}
