import AppKit
import Foundation
import Observation
import StarboardKit

@MainActor
@Observable
final class AppSession {
    let mode: LaunchMode
    let settings: AppSettings

    private(set) var accountID: AccountID
    private(set) var apps: [StoreApp] = []
    private(set) var reviews: [Review] = []
    private(set) var unreadCount = 0
    private(set) var unreadKeys: Set<ReviewKey> = []
    private(set) var summary: SummaryResult?
    private(set) var series: SeriesResult?
    private(set) var freshness = Freshness(dataThrough: nil, fetchedAt: nil, source: .cache, isStale: true)
    private(set) var reviewsAccess: AccessState = .disconnected
    private(set) var salesAccess: AccessState = .disconnected
    private(set) var analytics: AnalyticsResult?
    private(set) var analyticsOverview: [AnalyticsMetric: Decimal] = [:]
    private(set) var analyticsAccess: AnalyticsAccess = .disconnected
    private(set) var lastError: StarboardError?
    private(set) var isRefreshing = false
    private(set) var isConnected = false
    private(set) var connectedKeyID: String?
    var expandedReviewID: ReviewID?
    var connectError: String?
    var analyticsRequestError: String?
    private(set) var isRequestingAnalytics = false
    private var previewAnalyticsAccess: AnalyticsAccess?

    private var client: StarboardClient
    private var demoProvider: DemoProvider?
    private let clock: any Clock
    private let notifier = ReviewNotifier()
    private var refreshTask: Task<Void, Never>?
    private var retryAfter: Date?

    init(mode: LaunchMode, settings: AppSettings, loadLiveCredentials: Bool = true) {
        self.mode = mode
        self.settings = settings
        self.accountID = mode.isDemo ? DemoCatalog.accountID : AccountID("local")
        self.clock = mode.isDemo ? DemoCatalog.clock : SystemClock()
        let storage = FileStorage(directory: mode.storageDirectory)
        if mode.isDemo {
            let provider = DemoProvider(scenario: settings.demoScenario)
            self.demoProvider = provider
            self.client = StarboardClient(provider: provider, storage: storage, clock: clock)
        } else if loadLiveCredentials, let credentials = KeychainStore.load() {
            self.accountID = credentials.accountID
            self.isConnected = true
            self.connectedKeyID = credentials.keyID
            let provider = LiveProvider(
                transport: AppleConnectTransport(),
                credentials: KeychainCredentials(),
                clock: clock
            )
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
        if !isDemo {
            notifier.configure()
            notifier.onOpenReview = { [weak self] appID, reviewID in
                Task { await self?.openReview(appID: appID, reviewID: reviewID) }
            }
        }
        await client.loadFromStorage()
        if isDemo, settings.demoScenario == .offline {
            await seedOfflineCacheIfNeeded()
        }
        await refresh()
        startRefreshLoopIfNeeded()
    }

    func refresh() async {
        if let retryAfter, retryAfter > Date() {
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        let previousUnread = unreadKeys
        let result = await client.refresh()
        switch result {
        case .success:
            lastError = nil
            retryAfter = nil
        case .failure(let error):
            lastError = error
            if case .rateLimited(let seconds) = error {
                retryAfter = Date().addingTimeInterval(seconds ?? 60)
            }
        }
        await reloadQueries()
        await notifyIfNeeded(previousUnread: previousUnread)
    }

    func connect(
        keyID: String,
        issuerID: String,
        privateKeyPEM: String,
        vendorNumber: String,
        isIndividual: Bool
    ) async {
        guard !isDemo else { return }
        connectError = nil
        let trimmedKey = keyID.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedIssuer = issuerID.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedVendor = vendorNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty, privateKeyPEM.contains("BEGIN") else {
            connectError = String(localized: "Choose a .p8 key and enter the Key ID.")
            return
        }
        if !isIndividual, trimmedIssuer.isEmpty {
            connectError = String(localized: "Team keys need an Issuer ID.")
            return
        }
        let credentials = APICredentials(
            keyID: trimmedKey,
            issuerID: isIndividual ? nil : trimmedIssuer,
            privateKeyPEM: privateKeyPEM,
            vendorNumber: trimmedVendor.isEmpty ? nil : trimmedVendor,
            isIndividual: isIndividual
        )
        do {
            try KeychainStore.save(credentials)
        } catch {
            connectError = String(localized: "The key could not be saved in Keychain.")
            return
        }
        await client.clearAccountData()
        accountID = credentials.accountID
        isConnected = true
        connectedKeyID = credentials.keyID
        let provider = LiveProvider(
            transport: AppleConnectTransport(),
            credentials: KeychainCredentials(),
            clock: clock
        )
        await client.setProvider(provider)
        await refresh()
        startRefreshLoopIfNeeded()
    }

    func disconnect() async {
        guard !isDemo else { return }
        refreshTask?.cancel()
        refreshTask = nil
        KeychainStore.delete()
        await client.clearAccountData()
        await client.setProvider(DisconnectedProvider())
        accountID = AccountID("local")
        isConnected = false
        connectedKeyID = nil
        lastError = .disconnected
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

    func setAnalyticsPeriod(_ period: AnalyticsPeriod) async {
        settings.analyticsPeriod = period
        await reloadAnalytics()
    }

    func setAnalyticsMetric(_ metric: AnalyticsMetric) async {
        settings.analyticsMetric = metric
        await reloadAnalytics()
    }

    func setAnalyticsBreakdown(_ breakdown: AnalyticsBreakdown) async {
        settings.analyticsBreakdown = breakdown
        await reloadAnalytics()
    }

    func setAnalyticsTerritory(_ territory: String?) async {
        settings.analyticsTerritory = territory
        await reloadAnalytics()
    }

    func setAnalyticsSource(_ source: String?) async {
        settings.analyticsSource = source
        await reloadAnalytics()
    }

    func setPopoverTab(_ tab: PopoverTab) {
        settings.popoverTab = tab
    }

    func showAnalyticsMetricInMenuBar() {
        settings.menuBarMetric = .fromAnalytics(settings.analyticsMetric)
    }

    func requestAnalyticsReports() async {
        guard !isDemo, isConnected else { return }
        isRequestingAnalytics = true
        analyticsRequestError = nil
        defer { isRequestingAnalytics = false }
        do {
            try await client.requestAnalyticsReports()
            await reloadAnalytics()
        } catch StarboardError.permissionDenied {
            analyticsRequestError = String(localized: "Creating analytics reports needs an Admin API key.")
        } catch {
            analyticsRequestError = String(localized: "Starbar could not request analytics reports.")
        }
    }

    func applyPreviewAnalyticsAccess(_ access: AnalyticsAccess) {
        previewAnalyticsAccess = access
        analyticsAccess = access
    }

    func reloadAnalytics() async {
        let query = AnalyticsQuery(
            accountID: accountID,
            selection: settings.selection,
            period: settings.analyticsPeriod,
            metric: settings.analyticsMetric,
            breakdown: settings.analyticsBreakdown,
            territory: settings.analyticsTerritory,
            source: settings.analyticsSource
        )
        let result = await client.analytics(query)
        analytics = result
        analyticsAccess = previewAnalyticsAccess ?? result.access
        var overview: [AnalyticsMetric: Decimal] = [:]
        for metric in AnalyticsMetric.allCases {
            var metricQuery = query
            metricQuery.metric = metric
            metricQuery.breakdown = .date
            if let total = await client.analytics(metricQuery).total {
                overview[metric] = total
            }
        }
        analyticsOverview = overview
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

    func openReview(appID: AppID, reviewID: ReviewID) async {
        settings.popoverTab = .reviews
        await setSelection(.app(appID))
        if let review = reviews.first(where: { $0.id == reviewID }) {
            expandedReviewID = review.id
            await markRead(review)
        }
    }

    func enableNotifications() async {
        guard !isDemo else { return }
        let allowed = await notifier.requestAuthorization()
        settings.notificationsEnabled = allowed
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
        case .impressions, .productPageViews, .conversionRate, .analyticsFirstTimeDownloads, .redownloads, .updates, .taps:
            guard let metric = settings.menuBarMetric.analyticsMetric,
                  let value = analyticsOverview[metric] else { return nil }
            if metric == .conversionRate {
                return Formatters.percent(value).replacingOccurrences(of: "+", with: "")
            }
            return NSDecimalNumber(decimal: value).intValue.formatted()
        }
    }

    private func startRefreshLoopIfNeeded() {
        guard !isDemo, isConnected, refreshTask == nil else { return }
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10 * 60))
                guard !Task.isCancelled else { break }
                await self?.refresh()
            }
        }
    }

    private func notifyIfNeeded(previousUnread: Set<ReviewKey>) async {
        guard !isDemo, settings.notificationsEnabled, lastError == nil else { return }
        let fresh = reviews.filter { unreadKeys.contains($0.key) && !previousUnread.contains($0.key) }
        guard !fresh.isEmpty else { return }
        await notifier.post(
            reviews: fresh,
            appName: { [weak self] id in self?.appName(for: id) ?? id.rawValue },
            lowRatingsOnly: settings.notifyLowRatingsOnly
        )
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
        await reloadAnalytics()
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
