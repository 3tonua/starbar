import AppKit
import Foundation
import Observation
import StarboardKit

@MainActor
@Observable
final class AppSession {
    let mode: LaunchMode
    let settings: AppSettings
    let accountID: AccountID

    private(set) var apps: [StoreApp] = []
    private(set) var reviews: [Review] = []
    private(set) var unreadCount = 0
    private(set) var unreadKeys: Set<ReviewKey> = []
    private(set) var summary: SummaryResult?
    private(set) var series: SeriesResult?
    private(set) var freshness = Freshness(dataThrough: nil, fetchedAt: nil, source: .cache, isStale: true)
    private(set) var reviewsAccess: AccessState = .disconnected
    private(set) var salesAccess: AccessState = .disconnected
    private(set) var lastError: StarboardError?
    private(set) var isRefreshing = false
    var expandedReviewID: ReviewID?

    private var client: StarboardClient
    private var demoProvider: DemoProvider?
    private let clock: any Clock

    init(mode: LaunchMode, settings: AppSettings) {
        self.mode = mode
        self.settings = settings
        self.accountID = mode.isDemo ? DemoCatalog.accountID : AccountID("local")
        self.clock = mode.isDemo ? DemoCatalog.clock : SystemClock()
        let storage = FileStorage(directory: mode.storageDirectory)
        if mode.isDemo {
            let provider = DemoProvider(scenario: settings.demoScenario)
            self.demoProvider = provider
            self.client = StarboardClient(provider: provider, storage: storage, clock: clock)
        } else {
            self.client = StarboardClient(provider: DisconnectedProvider(), storage: storage, clock: clock)
        }
    }

    var isDemo: Bool { mode.isDemo }

    var selection: AppSelection { settings.selection }

    func start() async {
        if isDemo, CommandLine.arguments.contains("--demo") {
            try? FileManager.default.removeItem(at: mode.storageDirectory)
        }
        await client.loadFromStorage()
        if isDemo, settings.demoScenario == .offline {
            await seedOfflineCacheIfNeeded()
        }
        await refresh()
    }

    func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }
        let result = await client.refresh()
        switch result {
        case .success:
            lastError = nil
        case .failure(let error):
            lastError = error
        }
        await reloadQueries()
    }

    func applyScenario(_ scenario: DemoScenario) async {
        guard let demoProvider else { return }
        settings.demoScenario = scenario
        if scenario == .offline {
            await seedOfflineCacheIfNeeded()
        } else {
            await client.clearAccountData()
        }
        await demoProvider.setScenario(scenario)
        await refresh()
    }

    func resetDemo() async {
        guard isDemo else { return }
        settings.demoScenario = .healthy
        settings.select(.all)
        settings.reviewFilter = .all
        await client.clearAccountData()
        try? FileManager.default.removeItem(at: mode.storageDirectory)
        await demoProvider?.setScenario(.healthy)
        await refresh()
    }

    func setSelection(_ selection: AppSelection) async {
        settings.select(selection)
        await reloadQueries()
    }

    func setPeriod(_ period: MetricPeriod) async {
        settings.selectedPeriod = period
        await reloadQueries()
    }

    func setMetric(_ metric: MetricKind) async {
        settings.selectedMetric = metric
        await reloadQueries()
    }

    func setFilter(_ filter: ReviewFilter) async {
        settings.reviewFilter = filter
        await reloadQueries()
    }

    func markRead(_ review: Review) async {
        await client.markRead(review.key)
        await reloadQueries()
    }

    func toggleExpanded(_ review: Review) async {
        if expandedReviewID == review.id {
            expandedReviewID = nil
        } else {
            expandedReviewID = review.id
            await markRead(review)
        }
    }

    func appName(for id: AppID) -> String {
        apps.first(where: { $0.id == id })?.name ?? id.rawValue
    }

    func menuBarMetricText() -> String? {
        switch settings.menuBarMetric {
        case .none:
            return nil
        case .firstTimeDownloads:
            guard let value = summary?.downloads.downloads else { return nil }
            return Formatters.downloads(value)
        case .estimatedProceeds:
            guard let proceeds = summary?.proceeds.proceedsByCurrency, !proceeds.isEmpty else { return nil }
            if proceeds.count > 1 {
                return String(localized: "Mixed")
            }
            guard let entry = proceeds.first else { return nil }
            return Formatters.money(entry.value, currency: entry.key, compact: true)
        }
    }

    private func seedOfflineCacheIfNeeded() async {
        let loaded = await client.snapshot
        if loaded == nil {
            let storage = FileStorage(directory: mode.storageDirectory)
            try? await storage.save(StoredState(snapshot: DemoCatalog.snapshot(scenario: .healthy)))
            await client.loadFromStorage()
        }
    }

    private func reloadQueries() async {
        let appsResult = await client.listApps(account: accountID)
        apps = appsResult.apps
        unreadKeys = await client.unreadKeys()
        let reviewResult = await client.reviews(
            ReviewQuery(
                accountID: accountID,
                selection: settings.selection,
                filter: settings.reviewFilter,
                unreadKeys: unreadKeys
            )
        )
        reviews = reviewResult.reviews
        unreadCount = await client.reviews(
            ReviewQuery(accountID: accountID, selection: .all, filter: .all, unreadKeys: unreadKeys)
        ).unreadCount
        reviewsAccess = reviewResult.access
        freshness = reviewResult.freshness
        let summaryResult = await client.summary(
            SummaryQuery(accountID: accountID, selection: settings.selection, period: settings.selectedPeriod)
        )
        summary = summaryResult
        salesAccess = summaryResult.salesAccess
        series = await client.series(
            SeriesQuery(
                accountID: accountID,
                selection: settings.selection,
                period: settings.selectedPeriod,
                metric: settings.selectedMetric
            )
        )
        if lastError == nil, let error = await client.lastError {
            lastError = error
        }
        freshness = summaryResult.freshness
    }
}

enum Formatters {
    static func downloads(_ value: Int) -> String {
        value.formatted(.number.grouping(.automatic))
    }

    static func money(_ amount: Decimal, currency: CurrencyCode, compact: Bool = false) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.minimumFractionDigits = compact ? 0 : 2
        formatter.maximumFractionDigits = compact ? 0 : 2
        let number = formatter.string(from: amount as NSDecimalNumber) ?? "\(amount)"
        return "\(currency.rawValue) \(number)"
    }

    static func percent(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .percent
        formatter.maximumFractionDigits = 0
        formatter.positivePrefix = "+"
        return formatter.string(from: value as NSDecimalNumber) ?? ""
    }

    static func day(_ day: CalendarDay) -> String {
        let formatter = DateFormatter()
        formatter.calendar = ReportingCalendar.calendar
        formatter.timeZone = ReportingCalendar.timeZone
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: day.date())
    }

    static func dateTime(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    static func reviewDate(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }
}
