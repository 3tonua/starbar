import Foundation

public struct AccountID: Hashable, Sendable, Codable, RawRepresentable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ rawValue: String) { self.rawValue = rawValue }
}

public struct AppID: Hashable, Sendable, Codable, RawRepresentable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ rawValue: String) { self.rawValue = rawValue }
}

public struct ReviewID: Hashable, Sendable, Codable, RawRepresentable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ rawValue: String) { self.rawValue = rawValue }
}

/// Local identity of a review. Unread state is keyed this way and is independent of Apple's reply status.
public struct ReviewKey: Hashable, Sendable, Codable {
    public var accountID: AccountID
    public var appID: AppID
    public var reviewID: ReviewID

    public init(accountID: AccountID, appID: AppID, reviewID: ReviewID) {
        self.accountID = accountID
        self.appID = appID
        self.reviewID = reviewID
    }
}

public struct StoreApp: Hashable, Sendable, Codable, Identifiable {
    public var id: AppID
    public var name: String
    public var bundleID: String
    public var sku: String

    public init(id: AppID, name: String, bundleID: String, sku: String = "") {
        self.id = id
        self.name = name
        self.bundleID = bundleID
        self.sku = sku
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(AppID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        bundleID = try container.decode(String.self, forKey: .bundleID)
        sku = try container.decodeIfPresent(String.self, forKey: .sku) ?? ""
    }
}

public struct Review: Hashable, Sendable, Codable, Identifiable {
    public var id: ReviewID
    public var accountID: AccountID
    public var appID: AppID
    public var rating: Int
    public var title: String
    public var body: String
    public var territory: String
    public var createdAt: Date
    public var updatedAt: Date
    public var reviewerNickname: String
    public var hasResponse: Bool

    public init(
        id: ReviewID,
        accountID: AccountID,
        appID: AppID,
        rating: Int,
        title: String,
        body: String,
        territory: String,
        createdAt: Date,
        updatedAt: Date,
        reviewerNickname: String,
        hasResponse: Bool
    ) {
        self.id = id
        self.accountID = accountID
        self.appID = appID
        self.rating = rating
        self.title = title
        self.body = body
        self.territory = territory
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.reviewerNickname = reviewerNickname
        self.hasResponse = hasResponse
    }

    public var key: ReviewKey {
        ReviewKey(accountID: accountID, appID: appID, reviewID: id)
    }
}

public struct CurrencyCode: Hashable, Sendable, Codable, RawRepresentable, Comparable, CodingKeyRepresentable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue.uppercased() }
    public init(_ rawValue: String) { self.rawValue = rawValue.uppercased() }

    public static func < (lhs: CurrencyCode, rhs: CurrencyCode) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var codingKey: any CodingKey { StringCodingKey(rawValue) }

    public init?<T: CodingKey>(codingKey: T) {
        self.init(codingKey.stringValue)
    }
}

private struct StringCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ stringValue: String) { self.stringValue = stringValue }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

public struct Money: Hashable, Sendable, Codable {
    public var amount: Decimal
    public var currency: CurrencyCode

    public init(amount: Decimal, currency: CurrencyCode) {
        self.amount = amount
        self.currency = currency
    }
}

public enum MetricKind: String, Sendable, Codable, CaseIterable, Identifiable {
    case firstTimeDownloads
    case estimatedProceeds

    public var id: String { rawValue }
}

public enum DataSource: String, Sendable, Codable {
    case demo
    case appStoreConnect
    case cache
}

public enum CoverageStatus: String, Sendable, Codable {
    /// Every requested app-day has a measured value, including measured zeros.
    case complete
    /// Some days or apps are missing. Totals cover only measured values.
    case partial
    /// No measured values in the requested range.
    case missing
}

public struct Coverage: Hashable, Sendable, Codable {
    public var status: CoverageStatus
    public var measuredAppDays: Int
    public var missingAppDays: Int
    public var requestedAppDays: Int

    public init(status: CoverageStatus, measuredAppDays: Int, missingAppDays: Int, requestedAppDays: Int) {
        self.status = status
        self.measuredAppDays = measuredAppDays
        self.missingAppDays = missingAppDays
        self.requestedAppDays = requestedAppDays
    }

    public static let missing = Coverage(status: .missing, measuredAppDays: 0, missingAppDays: 0, requestedAppDays: 0)
}

public struct Freshness: Hashable, Sendable, Codable {
    /// Last reporting day included in sales data. Independent of `fetchedAt`.
    public var dataThrough: CalendarDay?
    public var fetchedAt: Date?
    public var source: DataSource
    public var isStale: Bool

    public init(dataThrough: CalendarDay?, fetchedAt: Date?, source: DataSource, isStale: Bool) {
        self.dataThrough = dataThrough
        self.fetchedAt = fetchedAt
        self.source = source
        self.isStale = isStale
    }
}

public enum AccessState: String, Sendable, Codable {
    case available
    case demo
    case disconnected
    case permissionDenied
    case offline
    case missingVendor
}

/// One app's measured sales for a reporting day. `nil` metrics mean the report was not available.
public struct DailyRecord: Hashable, Sendable, Codable {
    public var appID: AppID
    public var day: CalendarDay
    public var firstTimeDownloads: Int?
    public var updates: Int?
    public var redownloads: Int?
    public var proceeds: [Money]?

    public init(
        appID: AppID,
        day: CalendarDay,
        firstTimeDownloads: Int?,
        updates: Int? = nil,
        redownloads: Int? = nil,
        proceeds: [Money]?
    ) {
        self.appID = appID
        self.day = day
        self.firstTimeDownloads = firstTimeDownloads
        self.updates = updates
        self.redownloads = redownloads
        self.proceeds = proceeds
    }

    public var isMeasured: Bool {
        firstTimeDownloads != nil || proceeds != nil
    }
}

public struct Snapshot: Hashable, Sendable, Codable {
    public var accountID: AccountID
    public var apps: [StoreApp]
    public var reviews: [Review]
    public var dailyRecords: [DailyRecord]
    public var dataThrough: CalendarDay?
    public var fetchedAt: Date
    public var source: DataSource
    public var reviewsAccess: AccessState
    public var salesAccess: AccessState

    public init(
        accountID: AccountID,
        apps: [StoreApp],
        reviews: [Review],
        dailyRecords: [DailyRecord],
        dataThrough: CalendarDay?,
        fetchedAt: Date,
        source: DataSource,
        reviewsAccess: AccessState,
        salesAccess: AccessState
    ) {
        self.accountID = accountID
        self.apps = apps
        self.reviews = reviews
        self.dailyRecords = dailyRecords
        self.dataThrough = dataThrough
        self.fetchedAt = fetchedAt
        self.source = source
        self.reviewsAccess = reviewsAccess
        self.salesAccess = salesAccess
    }
}

public enum AppSelection: Hashable, Sendable, Codable {
    case all
    case app(AppID)

    public func includes(_ appID: AppID) -> Bool {
        switch self {
        case .all: true
        case .app(let selected): selected == appID
        }
    }
}

public enum ReviewFilter: String, Sendable, Codable, CaseIterable, Identifiable {
    case all
    case unread
    case unanswered

    public var id: String { rawValue }
}

public struct ReviewQuery: Hashable, Sendable {
    public var accountID: AccountID
    public var selection: AppSelection
    public var filter: ReviewFilter
    public var unreadKeys: Set<ReviewKey>

    public init(accountID: AccountID, selection: AppSelection, filter: ReviewFilter, unreadKeys: Set<ReviewKey>) {
        self.accountID = accountID
        self.selection = selection
        self.filter = filter
        self.unreadKeys = unreadKeys
    }
}

public struct SummaryQuery: Hashable, Sendable {
    public var accountID: AccountID
    public var selection: AppSelection
    public var period: MetricPeriod
    public var proceedsCurrency: CurrencyCode?

    public init(
        accountID: AccountID,
        selection: AppSelection,
        period: MetricPeriod,
        proceedsCurrency: CurrencyCode? = nil
    ) {
        self.accountID = accountID
        self.selection = selection
        self.period = period
        self.proceedsCurrency = proceedsCurrency
    }
}

public struct SeriesQuery: Hashable, Sendable {
    public var accountID: AccountID
    public var selection: AppSelection
    public var period: MetricPeriod
    public var metric: MetricKind
    public var proceedsCurrency: CurrencyCode?

    public init(
        accountID: AccountID,
        selection: AppSelection,
        period: MetricPeriod,
        metric: MetricKind,
        proceedsCurrency: CurrencyCode? = nil
    ) {
        self.accountID = accountID
        self.selection = selection
        self.period = period
        self.metric = metric
        self.proceedsCurrency = proceedsCurrency
    }
}

/// Change versus the preceding equal period. `relativeChange` is nil when the baseline is zero.
public struct PeriodComparison: Hashable, Sendable, Codable {
    public var current: Decimal
    public var previous: Decimal
    public var absoluteChange: Decimal
    public var relativeChange: Decimal?
    public var baselineIsZero: Bool
    public var comparable: Bool

    public init(
        current: Decimal,
        previous: Decimal,
        absoluteChange: Decimal,
        relativeChange: Decimal?,
        baselineIsZero: Bool,
        comparable: Bool
    ) {
        self.current = current
        self.previous = previous
        self.absoluteChange = absoluteChange
        self.relativeChange = relativeChange
        self.baselineIsZero = baselineIsZero
        self.comparable = comparable
    }
}

public struct MetricTotal: Hashable, Sendable, Codable {
    public var downloads: Int?
    public var proceedsByCurrency: [CurrencyCode: Decimal]
    public var coverage: Coverage
    public var comparison: PeriodComparison?
    public var proceedsComparisons: [CurrencyCode: PeriodComparison]

    public init(
        downloads: Int?,
        proceedsByCurrency: [CurrencyCode: Decimal],
        coverage: Coverage,
        comparison: PeriodComparison?,
        proceedsComparisons: [CurrencyCode: PeriodComparison]
    ) {
        self.downloads = downloads
        self.proceedsByCurrency = proceedsByCurrency
        self.coverage = coverage
        self.comparison = comparison
        self.proceedsComparisons = proceedsComparisons
    }
}

public struct SummaryResult: Hashable, Sendable, Codable {
    public var range: DateRange
    public var previousRange: DateRange
    public var downloads: MetricTotal
    public var proceeds: MetricTotal
    public var freshness: Freshness
    public var salesAccess: AccessState

    public init(
        range: DateRange,
        previousRange: DateRange,
        downloads: MetricTotal,
        proceeds: MetricTotal,
        freshness: Freshness,
        salesAccess: AccessState
    ) {
        self.range = range
        self.previousRange = previousRange
        self.downloads = downloads
        self.proceeds = proceeds
        self.freshness = freshness
        self.salesAccess = salesAccess
    }
}

public struct SeriesPoint: Hashable, Sendable, Codable, Identifiable {
    public var day: CalendarDay
    /// `nil` means the day was not measured. Zero is a measured value.
    public var value: Decimal?
    public var currency: CurrencyCode?

    public var id: CalendarDay { day }

    public init(day: CalendarDay, value: Decimal?, currency: CurrencyCode? = nil) {
        self.day = day
        self.value = value
        self.currency = currency
    }
}

public struct SeriesResult: Hashable, Sendable, Codable {
    public var metric: MetricKind
    public var range: DateRange
    public var points: [SeriesPoint]
    public var coverage: Coverage
    public var freshness: Freshness
    public var currency: CurrencyCode?

    public init(
        metric: MetricKind,
        range: DateRange,
        points: [SeriesPoint],
        coverage: Coverage,
        freshness: Freshness,
        currency: CurrencyCode?
    ) {
        self.metric = metric
        self.range = range
        self.points = points
        self.coverage = coverage
        self.freshness = freshness
        self.currency = currency
    }
}

public struct ReviewResult: Hashable, Sendable {
    public var reviews: [Review]
    public var unreadCount: Int
    public var freshness: Freshness
    public var access: AccessState

    public init(reviews: [Review], unreadCount: Int, freshness: Freshness, access: AccessState) {
        self.reviews = reviews
        self.unreadCount = unreadCount
        self.freshness = freshness
        self.access = access
    }
}

public struct AppListResult: Hashable, Sendable {
    public var apps: [StoreApp]
    public var freshness: Freshness

    public init(apps: [StoreApp], freshness: Freshness) {
        self.apps = apps
        self.freshness = freshness
    }
}

public enum StarboardError: Error, Sendable, Equatable {
    case offline
    case permissionDenied
    case disconnected
    case empty
    case decodingFailed
    case unauthorized
    case tokenExpired
    case rateLimited(retryAfter: TimeInterval?)
}

public struct StoredState: Hashable, Sendable, Codable {
    public var snapshot: Snapshot?
    public var readKeys: Set<ReviewKey>
    public var lastError: String?
    public var hasCompletedInitialSync: Bool
    public var analytics: AnalyticsSnapshot?

    public init(
        snapshot: Snapshot? = nil,
        readKeys: Set<ReviewKey> = [],
        lastError: String? = nil,
        hasCompletedInitialSync: Bool = false,
        analytics: AnalyticsSnapshot? = nil
    ) {
        self.snapshot = snapshot
        self.readKeys = readKeys
        self.lastError = lastError
        self.hasCompletedInitialSync = hasCompletedInitialSync
        self.analytics = analytics
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        snapshot = try container.decodeIfPresent(Snapshot.self, forKey: .snapshot)
        readKeys = try container.decodeIfPresent(Set<ReviewKey>.self, forKey: .readKeys) ?? []
        lastError = try container.decodeIfPresent(String.self, forKey: .lastError)
        hasCompletedInitialSync = try container.decodeIfPresent(Bool.self, forKey: .hasCompletedInitialSync) ?? false
        analytics = try container.decodeIfPresent(AnalyticsSnapshot.self, forKey: .analytics)
    }
}

public struct APICredentials: Sendable, Equatable {
    public var keyID: String
    public var issuerID: String?
    public var privateKeyPEM: String
    public var vendorNumber: String?
    public var isIndividual: Bool

    public init(
        keyID: String,
        issuerID: String?,
        privateKeyPEM: String,
        vendorNumber: String? = nil,
        isIndividual: Bool = false
    ) {
        self.keyID = keyID
        self.issuerID = issuerID
        self.privateKeyPEM = privateKeyPEM
        self.vendorNumber = vendorNumber
        self.isIndividual = isIndividual
    }

    public var accountID: AccountID {
        if isIndividual {
            return AccountID("individual-\(keyID)")
        }
        return AccountID(issuerID ?? keyID)
    }
}
