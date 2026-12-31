import Foundation

public protocol DataProvider: Sendable {
    func fetchSnapshot() async throws -> Snapshot
    func fetchAnalytics() async throws -> AnalyticsSnapshot
    func requestAnalyticsReports() async throws
}

extension DataProvider {
    public func fetchAnalytics() async throws -> AnalyticsSnapshot {
        throw StarboardError.disconnected
    }

    public func requestAnalyticsReports() async throws {
        throw StarboardError.disconnected
    }
}

/// Read-only query surface shared by the Mac app and a future adapter.
public actor StarboardClient {
    private var provider: any DataProvider
    private let storage: any SnapshotStorage
    private let clock: any Clock
    private var state: StoredState
    private var lastFetchError: StarboardError?
    private var inFlight: Task<Result<Snapshot, StarboardError>, Never>?

    public init(provider: any DataProvider, storage: any SnapshotStorage, clock: any Clock) {
        self.provider = provider
        self.storage = storage
        self.clock = clock
        self.state = StoredState()
    }

    public func setProvider(_ provider: any DataProvider) {
        self.provider = provider
    }

    public func loadFromStorage() async {
        if let loaded = try? await storage.load() {
            state = loaded
        }
    }

    public var snapshot: Snapshot? { state.snapshot }
    public var lastError: StarboardError? { lastFetchError }
    public var readKeys: Set<ReviewKey> { state.readKeys }

    @discardableResult
    public func refresh() async -> Result<Snapshot, StarboardError> {
        if let inFlight {
            return await inFlight.value
        }
        let task = Task { await self.performRefresh() }
        inFlight = task
        let result = await task.value
        inFlight = nil
        return result
    }

    public var newlyUnreadReviews: [Review] {
        guard let snapshot = state.snapshot else { return [] }
        let unread = unreadKeys()
        return snapshot.reviews.filter { unread.contains($0.key) }
    }

    private func performRefresh() async -> Result<Snapshot, StarboardError> {
        do {
            let incoming = try await provider.fetchSnapshot()
            let previousReviews = Dictionary(uniqueKeysWithValues: (state.snapshot?.reviews ?? []).map { ($0.key, $0) })
            let merged = merge(existing: state.snapshot, incoming: incoming)
            if incoming.source == .appStoreConnect, !state.hasCompletedInitialSync {
                state.readKeys.formUnion(merged.reviews.map(\.key))
                state.hasCompletedInitialSync = true
            } else if incoming.source == .appStoreConnect {
                for review in merged.reviews {
                    if let previous = previousReviews[review.key],
                       previous.title != review.title || previous.body != review.body || previous.rating != review.rating {
                        state.readKeys.remove(review.key)
                    }
                }
            }
            state.snapshot = merged
            if let analytics = try? await provider.fetchAnalytics() {
                state.analytics = analytics
            }
            state.lastError = nil
            lastFetchError = nil
            try? await storage.save(state)
            return .success(merged)
        } catch let error as StarboardError {
            lastFetchError = error
            state.lastError = String(describing: error)
            try? await storage.save(state)
            return .failure(error)
        } catch {
            lastFetchError = .offline
            state.lastError = "offline"
            try? await storage.save(state)
            return .failure(.offline)
        }
    }

    public func markRead(_ key: ReviewKey) async {
        state.readKeys.insert(key)
        try? await storage.save(state)
    }

    public func markUnread(_ key: ReviewKey) async {
        state.readKeys.remove(key)
        try? await storage.save(state)
    }

    public func unreadKeys() -> Set<ReviewKey> {
        guard let snapshot = state.snapshot else { return [] }
        let all = Set(snapshot.reviews.map(\.key))
        return all.subtracting(state.readKeys)
    }

    public func listApps(account: AccountID) -> AppListResult {
        let snapshot = matchingSnapshot(account: account)
        return AppListResult(
            apps: snapshot?.apps ?? [],
            freshness: Aggregation.freshness(snapshot: snapshot, source: snapshot?.source ?? .cache, isStale: isStale)
        )
    }

    public func reviews(_ query: ReviewQuery) -> ReviewResult {
        let snapshot = matchingSnapshot(account: query.accountID)
        let unread = unreadKeys()
        var reviews = snapshot?.reviews ?? []
        reviews = reviews.filter { query.selection.includes($0.appID) }
        switch query.filter {
        case .all:
            break
        case .unread:
            reviews = reviews.filter { unread.contains($0.key) }
        case .unanswered:
            reviews = reviews.filter { !$0.hasResponse }
        }
        reviews.sort { $0.createdAt > $1.createdAt }
        return ReviewResult(
            reviews: reviews,
            unreadCount: unread.filter { key in
                snapshot?.reviews.contains(where: { $0.key == key && query.selection.includes($0.appID) }) ?? false
            }.count,
            freshness: Aggregation.freshness(snapshot: snapshot, source: snapshot?.source ?? .cache, isStale: isStale),
            access: snapshot?.reviewsAccess ?? accessFromError
        )
    }

    public func summary(_ query: SummaryQuery) -> SummaryResult {
        let snapshot = matchingSnapshot(account: query.accountID)
        let end = snapshot?.dataThrough ?? CalendarDay(clock.now).adding(days: -1)
        let range = query.period.range(endingOn: end)
        let previous = range.precedingEqual
        let emptyDownloads = MetricTotal(
            downloads: nil,
            proceedsByCurrency: [:],
            coverage: .missing,
            comparison: nil,
            proceedsComparisons: [:]
        )
        guard let snapshot else {
            return SummaryResult(
                range: range,
                previousRange: previous,
                downloads: emptyDownloads,
                proceeds: emptyDownloads,
                freshness: Aggregation.freshness(snapshot: nil, source: .cache, isStale: true),
                salesAccess: accessFromError
            )
        }

        let currentDownloads = Aggregation.downloadTotal(snapshot: snapshot, selection: query.selection, range: range)
        let previousDownloads = Aggregation.downloadTotal(snapshot: snapshot, selection: query.selection, range: previous)
        let downloadComparison = Aggregation.comparison(
            current: currentDownloads.value.map { Decimal($0) },
            previous: previousDownloads.value.map { Decimal($0) },
            currentCoverage: currentDownloads.coverage,
            previousCoverage: previousDownloads.coverage
        )

        let currentProceeds = Aggregation.proceedsTotal(
            snapshot: snapshot,
            selection: query.selection,
            range: range,
            currency: query.proceedsCurrency
        )
        let previousProceeds = Aggregation.proceedsTotal(
            snapshot: snapshot,
            selection: query.selection,
            range: previous,
            currency: query.proceedsCurrency
        )
        var proceedsComparisons: [CurrencyCode: PeriodComparison] = [:]
        for (currency, amount) in currentProceeds.values {
            if let comparison = Aggregation.comparison(
                current: amount,
                previous: previousProceeds.values[currency],
                currentCoverage: currentProceeds.coverage,
                previousCoverage: previousProceeds.coverage
            ) {
                proceedsComparisons[currency] = comparison
            }
        }

        let downloads = MetricTotal(
            downloads: currentDownloads.value,
            proceedsByCurrency: [:],
            coverage: currentDownloads.coverage,
            comparison: downloadComparison,
            proceedsComparisons: [:]
        )
        let proceeds = MetricTotal(
            downloads: nil,
            proceedsByCurrency: currentProceeds.values,
            coverage: currentProceeds.coverage,
            comparison: currentProceeds.values.count == 1 ? proceedsComparisons.values.first : nil,
            proceedsComparisons: proceedsComparisons
        )
        return SummaryResult(
            range: range,
            previousRange: previous,
            downloads: downloads,
            proceeds: proceeds,
            freshness: Aggregation.freshness(snapshot: snapshot, source: snapshot.source, isStale: isStale),
            salesAccess: snapshot.salesAccess
        )
    }

    public func requestAnalyticsReports() async throws {
        try await provider.requestAnalyticsReports()
        if let analytics = try? await provider.fetchAnalytics() {
            state.analytics = analytics
            try? await storage.save(state)
        }
    }

    public func analytics(_ query: AnalyticsQuery) -> AnalyticsResult {
        let snapshot = state.analytics.flatMap { $0.accountID == query.accountID ? $0 : nil }
        return AnalyticsAggregation.result(
            snapshot: snapshot,
            query: query,
            clock: clock,
            isStale: isStale
        )
    }

    public func series(_ query: SeriesQuery) -> SeriesResult {
        let snapshot = matchingSnapshot(account: query.accountID)
        let end = snapshot?.dataThrough ?? CalendarDay(clock.now).adding(days: -1)
        let range = query.period.range(endingOn: end)
        guard let snapshot else {
            return SeriesResult(
                metric: query.metric,
                range: range,
                points: range.days.map { SeriesPoint(day: $0, value: nil) },
                coverage: .missing,
                freshness: Aggregation.freshness(snapshot: nil, source: .cache, isStale: true),
                currency: query.proceedsCurrency
            )
        }
        let built = Aggregation.seriesPoints(
            snapshot: snapshot,
            selection: query.selection,
            range: range,
            metric: query.metric,
            currency: query.proceedsCurrency
        )
        return SeriesResult(
            metric: query.metric,
            range: range,
            points: built.points,
            coverage: built.coverage,
            freshness: Aggregation.freshness(snapshot: snapshot, source: snapshot.source, isStale: isStale),
            currency: built.currency
        )
    }

    public func clearAccountData() async {
        state = StoredState()
        lastFetchError = nil
        inFlight = nil
        try? await storage.clear()
    }

    private var isStale: Bool {
        lastFetchError != nil
    }

    private var accessFromError: AccessState {
        switch lastFetchError {
        case .offline: .offline
        case .permissionDenied: .permissionDenied
        case .disconnected: .disconnected
        case .unauthorized, .tokenExpired: .disconnected
        case .rateLimited: snapshotAccessFallback
        case .empty, .decodingFailed, .none: .disconnected
        }
    }

    private var snapshotAccessFallback: AccessState {
        state.snapshot?.reviewsAccess ?? .offline
    }

    private func matchingSnapshot(account: AccountID) -> Snapshot? {
        guard let snapshot = state.snapshot, snapshot.accountID == account else { return nil }
        return snapshot
    }

    private func merge(existing: Snapshot?, incoming: Snapshot) -> Snapshot {
        guard let existing, existing.accountID == incoming.accountID else {
            var fresh = incoming
            fresh.reviews = ReviewDeduper.deduplicate(incoming.reviews)
            fresh.dailyRecords = ReviewDeduper.mergeDailyRecords(existing: [], incoming: incoming.dailyRecords)
            return fresh
        }
        var merged = incoming
        merged.reviews = ReviewDeduper.deduplicate(existing.reviews + incoming.reviews)
        merged.dailyRecords = ReviewDeduper.mergeDailyRecords(
            existing: existing.dailyRecords,
            incoming: incoming.dailyRecords
        )
        if merged.apps.isEmpty {
            merged.apps = existing.apps
        }
        return merged
    }
}
