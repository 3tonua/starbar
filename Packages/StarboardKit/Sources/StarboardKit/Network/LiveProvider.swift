import Foundation

public actor LiveProvider: DataProvider {
    private let client: AppStoreConnectClient
    private let credentials: any CredentialProviding
    private let clock: any Clock
    private let salesDayCount: Int
    private var cachedSales: [DailyRecord] = []
    private var cachedDataThrough: CalendarDay?

    public init(
        transport: any HTTPTransport,
        credentials: any CredentialProviding,
        clock: any Clock,
        salesDayCount: Int = 60
    ) {
        self.client = AppStoreConnectClient(transport: transport, credentials: credentials, clock: clock)
        self.credentials = credentials
        self.clock = clock
        self.salesDayCount = salesDayCount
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
