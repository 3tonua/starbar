import Foundation

public enum AnalyticsMetric: String, Sendable, Codable, CaseIterable, Identifiable {
    case impressions
    case productPageViews
    case conversionRate
    case firstTimeDownloads
    case redownloads
    case updates
    case taps

    public var id: String { rawValue }
}

public enum AnalyticsBreakdown: String, Sendable, Codable, CaseIterable, Identifiable {
    case date
    case territory
    case source

    public var id: String { rawValue }
}

public enum AnalyticsPeriod: String, Sendable, Codable, CaseIterable, Identifiable {
    case last7Days
    case last30Days
    case last90Days

    public var id: String { rawValue }

    public var dayCount: Int {
        switch self {
        case .last7Days: 7
        case .last30Days: 30
        case .last90Days: 90
        }
    }

    public func range(endingOn end: CalendarDay) -> DateRange {
        DateRange(start: end.adding(days: -(dayCount - 1)), end: end)
    }
}

public enum AnalyticsAccess: String, Sendable, Codable {
    case available
    case demo
    case disconnected
    case permissionDenied
    case offline
    /// Apple generates Analytics Reports only after an Admin creates a report request.
    case missingRequest
    /// A request exists, but Apple has not published the first report files yet.
    case awaitingReports
}

public struct AnalyticsFact: Hashable, Sendable, Codable {
    public var appID: AppID
    public var day: CalendarDay
    public var territory: String
    public var source: String
    public var impressions: Int
    public var productPageViews: Int
    public var taps: Int
    public var firstTimeDownloads: Int
    public var redownloads: Int
    public var updates: Int

    public init(
        appID: AppID,
        day: CalendarDay,
        territory: String,
        source: String,
        impressions: Int = 0,
        productPageViews: Int = 0,
        taps: Int = 0,
        firstTimeDownloads: Int = 0,
        redownloads: Int = 0,
        updates: Int = 0
    ) {
        self.appID = appID
        self.day = day
        self.territory = territory
        self.source = source
        self.impressions = impressions
        self.productPageViews = productPageViews
        self.taps = taps
        self.firstTimeDownloads = firstTimeDownloads
        self.redownloads = redownloads
        self.updates = updates
    }
}

public struct AnalyticsSnapshot: Hashable, Sendable, Codable {
    public var accountID: AccountID
    public var facts: [AnalyticsFact]
    public var dataThrough: CalendarDay?
    public var fetchedAt: Date
    public var source: DataSource
    public var access: AnalyticsAccess

    public init(
        accountID: AccountID,
        facts: [AnalyticsFact],
        dataThrough: CalendarDay?,
        fetchedAt: Date,
        source: DataSource,
        access: AnalyticsAccess
    ) {
        self.accountID = accountID
        self.facts = facts
        self.dataThrough = dataThrough
        self.fetchedAt = fetchedAt
        self.source = source
        self.access = access
    }
}

public struct AnalyticsQuery: Hashable, Sendable {
    public var accountID: AccountID
    public var selection: AppSelection
    public var period: AnalyticsPeriod
    public var metric: AnalyticsMetric
    public var breakdown: AnalyticsBreakdown
    public var territory: String?
    public var source: String?

    public init(
        accountID: AccountID,
        selection: AppSelection,
        period: AnalyticsPeriod,
        metric: AnalyticsMetric,
        breakdown: AnalyticsBreakdown,
        territory: String? = nil,
        source: String? = nil
    ) {
        self.accountID = accountID
        self.selection = selection
        self.period = period
        self.metric = metric
        self.breakdown = breakdown
        self.territory = territory
        self.source = source
    }
}

public struct AnalyticsPoint: Hashable, Sendable, Identifiable {
    public var key: String
    public var day: CalendarDay?
    public var value: Decimal?
    public var id: String { key }

    public init(key: String, day: CalendarDay? = nil, value: Decimal?) {
        self.key = key
        self.day = day
        self.value = value
    }
}

public struct AnalyticsResult: Hashable, Sendable {
    public var range: DateRange
    public var metric: AnalyticsMetric
    public var breakdown: AnalyticsBreakdown
    public var total: Decimal?
    public var points: [AnalyticsPoint]
    public var territories: [String]
    public var sources: [String]
    public var freshness: Freshness
    public var access: AnalyticsAccess
    public var coverage: CoverageStatus

    public init(
        range: DateRange,
        metric: AnalyticsMetric,
        breakdown: AnalyticsBreakdown,
        total: Decimal?,
        points: [AnalyticsPoint],
        territories: [String],
        sources: [String],
        freshness: Freshness,
        access: AnalyticsAccess,
        coverage: CoverageStatus
    ) {
        self.range = range
        self.metric = metric
        self.breakdown = breakdown
        self.total = total
        self.points = points
        self.territories = territories
        self.sources = sources
        self.freshness = freshness
        self.access = access
        self.coverage = coverage
    }
}
