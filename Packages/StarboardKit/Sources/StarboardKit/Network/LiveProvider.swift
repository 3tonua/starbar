import Foundation

public actor LiveProvider: DataProvider {
    private let client: AppStoreConnectClient
    private let credentials: any CredentialProviding
    private let clock: any Clock
    private let salesDayCount: Int
    private let analyticsFetcher: LiveAnalyticsFetcher
    private var cachedSales: [DailyRecord] = []
    private var cachedDataThrough: CalendarDay?
    public private(set) var latestAnalytics: AnalyticsSnapshot?

    public init(
        transport: any HTTPTransport,
        credentials: any CredentialProviding,
        clock: any Clock,
        salesDayCount: Int = 60,
        segmentTransport: AnalyticsSegmentTransport = AnalyticsSegmentTransport()
    ) {
        let client = AppStoreConnectClient(transport: transport, credentials: credentials, clock: clock)
        self.client = client
        self.credentials = credentials
        self.clock = clock
        self.salesDayCount = salesDayCount
        self.analyticsFetcher = LiveAnalyticsFetcher(client: client, segments: segmentTransport, clock: clock)
    }

    public func requestAnalyticsReports() async throws {
        let creds = try await credentials.credentials()
        let apps = try await client.listApps()
        try await analyticsFetcher.requestOngoingReports(apps: apps)
        latestAnalytics = try await analyticsFetcher.fetch(accountID: creds.accountID, apps: apps)
    }

    public func fetchAnalytics() async throws -> AnalyticsSnapshot {
        if let latestAnalytics {
            return latestAnalytics
        }
        _ = try await fetchSnapshot()
        if let latestAnalytics {
            return latestAnalytics
        }
        throw StarboardError.offline
    }

    public func fetchSnapshot() async throws -> Snapshot {
        let creds = try await credentials.credentials()
        let accountID = creds.accountID
        let apps: [StoreApp]
        do {
            apps = try await client.listApps()
        } catch let error as StarboardError {
            throw error
        }

        var reviews: [Review] = []
        var reviewsAccess: AccessState = .available
        do {
            for app in apps {
                reviews.append(contentsOf: try await client.listReviews(appID: app.id, accountID: accountID))
            }
            reviews = ReviewDeduper.deduplicate(reviews)
        } catch StarboardError.permissionDenied {
            reviewsAccess = .permissionDenied
        } catch let error as StarboardError {
            throw error
        }

        var salesAccess: AccessState = .available
        var records = cachedSales
        var dataThrough = cachedDataThrough
        if let vendor = creds.vendorNumber, !vendor.isEmpty {
            do {
                let fetched = try await fetchSales(vendorNumber: vendor, apps: apps)
                records = fetched.records
                dataThrough = fetched.dataThrough
                cachedSales = records
                cachedDataThrough = dataThrough
            } catch StarboardError.permissionDenied {
                salesAccess = .permissionDenied
            } catch {
                salesAccess = records.isEmpty ? .offline : .available
            }
        } else {
            salesAccess = .missingVendor
            records = []
            dataThrough = nil
        }

        if reviewsAccess == .permissionDenied, apps.isEmpty {
            throw StarboardError.permissionDenied
        }

        do {
            latestAnalytics = try await analyticsFetcher.fetch(accountID: accountID, apps: apps)
        } catch StarboardError.permissionDenied {
            latestAnalytics = AnalyticsSnapshot(
                accountID: accountID,
                facts: latestAnalytics?.facts ?? [],
                dataThrough: latestAnalytics?.dataThrough,
                fetchedAt: clock.now,
                source: .appStoreConnect,
                access: .permissionDenied
            )
        } catch {
            if latestAnalytics == nil {
                latestAnalytics = AnalyticsSnapshot(
                    accountID: accountID,
                    facts: [],
                    dataThrough: nil,
                    fetchedAt: clock.now,
                    source: .appStoreConnect,
                    access: .offline
                )
            }
        }

        return Snapshot(
            accountID: accountID,
            apps: apps,
            reviews: reviews,
            dailyRecords: records,
            dataThrough: dataThrough,
            fetchedAt: clock.now,
            source: .appStoreConnect,
            reviewsAccess: reviewsAccess,
            salesAccess: salesAccess
        )
    }

    private func fetchSales(vendorNumber: String, apps: [StoreApp]) async throws -> (records: [DailyRecord], dataThrough: CalendarDay?) {
        let yesterday = CalendarDay(clock.now).adding(days: -1)
        var records: [DailyRecord] = []
        var latest: CalendarDay?
        let cachedByDay = Dictionary(grouping: cachedSales, by: \.day)
        for offset in 0..<salesDayCount {
            let day = yesterday.adding(days: -offset)
            let shouldRefetch = offset < 3 || cachedByDay[day] == nil
            if !shouldRefetch, let cached = cachedByDay[day] {
                records.append(contentsOf: cached)
                if latest == nil || day > latest! {
                    latest = day
                }
                continue
            }
            guard let payload = try await client.downloadDailySales(vendorNumber: vendorNumber, day: day) else {
                continue
            }
            let rows = try SalesReportParser.parse(payload)
            records.append(contentsOf: SalesReportParser.dailyRecords(rows: rows, apps: apps, day: day))
            if latest == nil || day > latest! {
                latest = day
            }
        }
        return (records, latest)
    }
}
