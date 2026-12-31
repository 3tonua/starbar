import CryptoKit
import Foundation
import Testing
@testable import StarboardKit

struct LiveConnectTests {
    let clock = FixedClock(now: DemoCatalog.fixedNow)
    let key = P256.Signing.PrivateKey()

    @Test func jwtUsesES256AndTeamIssuer() throws {
        let token = try JWTSigner.token(credentials: credentials(), now: clock.now)
        let parts = token.split(separator: ".")
        #expect(parts.count == 3)
        let header = try decodeJSON(String(parts[0]))
        let payload = try decodeJSON(String(parts[1]))
        #expect(header["alg"] as? String == "ES256")
        #expect(header["kid"] as? String == "KEY123")
        #expect(payload["iss"] as? String == "issuer-demo")
        #expect(payload["aud"] as? String == "appstoreconnect-v1")
        #expect((payload["exp"] as? Int ?? 0) - (payload["iat"] as? Int ?? 0) <= 20 * 60)
    }

    @Test func paginationFollowsNextLinksAndKeepsHost() async throws {
        let transport = ScriptedTransport()
        await transport.enqueue(jsonExchange(pathContains: "/v1/apps", body: appsPage(next: "https://api.appstoreconnect.apple.com/v1/apps?cursor=2", ids: ["1001"])))
        await transport.enqueue(jsonExchange(pathContains: "cursor=2", body: appsPage(next: nil, ids: ["1002"])))
        await transport.enqueue(jsonExchange(pathContains: "/v1/apps/1001/customerReviews", body: reviewsPage(next: "https://api.appstoreconnect.apple.com/v1/apps/1001/customerReviews?cursor=r2", ids: ["rev-1"])))
        await transport.enqueue(jsonExchange(pathContains: "cursor=r2", body: reviewsPage(next: nil, ids: ["rev-2"])))
        await transport.enqueue(jsonExchange(pathContains: "/v1/apps/1002/customerReviews", body: reviewsPage(next: nil, ids: ["rev-3"])))

        let client = AppStoreConnectClient(transport: transport, credentials: StaticCredentials(credentials()), clock: clock)
        let apps = try await client.listApps()
        #expect(apps.map(\.id.rawValue) == ["1001", "1002"])
        let reviews = try await client.listReviews(appID: AppID("1001"), accountID: credentials().accountID)
        #expect(reviews.map(\.id.rawValue) == ["rev-1", "rev-2"])
    }

    @Test func unauthorizedResponseRenewsTheTokenOnce() async throws {
        let transport = ScriptedTransport()
        await transport.enqueue(statusExchange(pathContains: "/v1/apps", status: 401))
        await transport.enqueue(jsonExchange(pathContains: "/v1/apps", body: appsPage(next: nil, ids: ["1001"])))
        let client = AppStoreConnectClient(transport: transport, credentials: StaticCredentials(credentials()), clock: clock)
        let apps = try await client.listApps()
        #expect(apps.count == 1)
        let requests = await transport.requests
        #expect(requests.count == 2)
    }

    @Test func forbiddenSalesDoNotHideReviews() async throws {
        let transport = ScriptedTransport()
        await enqueueHappyReviews(on: transport)
        await transport.enqueue(statusExchange(pathContains: "salesReports", status: 403))
        let provider = LiveProvider(
            transport: transport,
            credentials: StaticCredentials(credentials(vendor: "80012345")),
            clock: clock,
            salesDayCount: 1
        )
        let snapshot = try await provider.fetchSnapshot()
        #expect(snapshot.reviews.isEmpty == false)
        #expect(snapshot.salesAccess == .permissionDenied)
        #expect(snapshot.dailyRecords.isEmpty)
    }

    @Test func rateLimitSurfacesRetryAfter() async throws {
        let transport = ScriptedTransport()
        await transport.enqueue(
            ScriptedTransport.Exchange(
                matcher: { $0.url?.path.contains("/v1/apps") == true },
                response: HTTPResponse(statusCode: 429, headers: ["Retry-After": "12"], body: Data())
            )
        )
        let provider = LiveProvider(
            transport: transport,
            credentials: StaticCredentials(credentials()),
            clock: clock,
            salesDayCount: 1
        )
        await #expect(throws: StarboardError.rateLimited(retryAfter: 12)) {
            try await provider.fetchSnapshot()
        }
    }

    @Test func silentFirstSyncMarksHistoricalReviewsRead() async throws {
        let snapshot = Snapshot(
            accountID: credentials().accountID,
            apps: [StoreApp(id: AppID("1001"), name: "Harbor Notes", bundleID: "com.example.harbornotes")],
            reviews: [
                Review(
                    id: ReviewID("rev-1"),
                    accountID: credentials().accountID,
                    appID: AppID("1001"),
                    rating: 2,
                    title: "Search misses tags",
                    body: "Tags are skipped.",
                    territory: "US",
                    createdAt: clock.now,
                    updatedAt: clock.now,
                    reviewerNickname: "north.pier",
                    hasResponse: false
                ),
            ],
            dailyRecords: [],
            dataThrough: nil,
            fetchedAt: clock.now,
            source: .appStoreConnect,
            reviewsAccess: .available,
            salesAccess: .missingVendor
        )
        let client = StarboardClient(provider: StaticLiveProvider(snapshot: snapshot), storage: MemoryStorage(), clock: clock)
        await client.refresh()
        #expect(await client.unreadKeys().isEmpty)
        #expect(await client.newlyUnreadReviews.isEmpty)
    }

    @Test func laterReviewEditsBecomeUnread() async throws {
        let account = credentials().accountID
        var review = Review(
            id: ReviewID("rev-1"),
            accountID: account,
            appID: AppID("1001"),
            rating: 2,
            title: "Search misses tags",
            body: "Tags are skipped.",
            territory: "US",
            createdAt: clock.now,
            updatedAt: clock.now,
            reviewerNickname: "north.pier",
            hasResponse: false
        )
        let first = Snapshot(
            accountID: account,
            apps: [StoreApp(id: AppID("1001"), name: "Harbor Notes", bundleID: "com.example.harbornotes")],
            reviews: [review],
            dailyRecords: [],
            dataThrough: nil,
            fetchedAt: clock.now,
            source: .appStoreConnect,
            reviewsAccess: .available,
            salesAccess: .missingVendor
        )
        let provider = MutableLiveProvider(snapshot: first)
        let client = StarboardClient(provider: provider, storage: MemoryStorage(), clock: clock)
        await client.refresh()
        review.title = "Search misses tags after edit"
        review.updatedAt = clock.now.addingTimeInterval(60)
        await provider.replace(first.replacing(reviews: [review]))
        await client.refresh()
        #expect(await client.unreadKeys().isEmpty == false)
    }

    @Test func missingSalesReportIsNotAZero() async throws {
        let transport = ScriptedTransport()
        await enqueueHappyReviews(on: transport)
        await transport.enqueue(statusExchange(pathContains: "salesReports", status: 404))
        let provider = LiveProvider(
            transport: transport,
            credentials: StaticCredentials(credentials(vendor: "80012345")),
            clock: clock,
            salesDayCount: 1
        )
        let snapshot = try await provider.fetchSnapshot()
        #expect(snapshot.dailyRecords.isEmpty)
        #expect(snapshot.dataThrough == nil)
        #expect(snapshot.salesAccess == .available)
    }

    @Test func liveSalesImportIsIdempotentAcrossRefreshes() async throws {
        let transport = ScriptedTransport()
        await enqueueHappyReviews(on: transport)
        let tsv = """
        SKU\tProduct Type Identifier\tUnits\tDeveloper Proceeds\tApple Identifier\tParent Identifier\tCurrency of Proceeds\tBegin Date
        sku-1001\t1\t4\t1.40\t1001\t\tUSD\t12/29/2026
        sku-1002\t1F\t2\t0.85\t1002\t\tEUR\t12/29/2026
        """
        let gzipped = try Gzip.compress(Data(tsv.utf8))
        await transport.enqueue(
            ScriptedTransport.Exchange(
                matcher: { $0.url?.absoluteString.contains("salesReports") == true },
                response: HTTPResponse(statusCode: 200, headers: [:], body: gzipped)
            )
        )
        let provider = LiveProvider(
            transport: transport,
            credentials: StaticCredentials(credentials(vendor: "80012345")),
            clock: clock,
            salesDayCount: 1
        )
        let client = StarboardClient(provider: provider, storage: MemoryStorage(), clock: clock)
        await client.refresh()
        let first = await client.summary(
            SummaryQuery(accountID: credentials(vendor: "80012345").accountID, selection: .all, period: .last7Days)
        )
        await enqueueHappyReviews(on: transport)
        await client.refresh()
        let second = await client.summary(
            SummaryQuery(accountID: credentials(vendor: "80012345").accountID, selection: .all, period: .last7Days)
        )
        #expect(first.downloads.downloads == 6)
        #expect(second.downloads.downloads == 6)
        #expect(first.proceeds.proceedsByCurrency[CurrencyCode("USD")] == Decimal(string: "5.60"))
        #expect(first.proceeds.proceedsByCurrency[CurrencyCode("EUR")] == Decimal(string: "1.70"))
        #expect(await client.snapshot?.dailyRecords.count == 2)
    }

    @Test func disconnectClearsStoredAccountData() async throws {
        let storage = MemoryStorage()
        let client = StarboardClient(
            provider: DemoProvider(scenario: .healthy),
            storage: storage,
            clock: DemoCatalog.clock
        )
        await client.refresh()
        await client.clearAccountData()
        #expect(await client.snapshot == nil)
        let loaded = try await storage.load()
        #expect(loaded.snapshot == nil)
    }

    @Test func offlineLiveRefreshKeepsTheLastSnapshot() async throws {
        let storage = MemoryStorage()
        let snapshot = DemoCatalog.snapshot(scenario: .healthy)
        try await storage.save(StoredState(snapshot: snapshot, hasCompletedInitialSync: true))
        let client = StarboardClient(provider: FailingProvider(), storage: storage, clock: DemoCatalog.clock)
        await client.loadFromStorage()
        let result = await client.refresh()
        #expect(result == .failure(.offline))
        #expect(await client.snapshot?.reviews.count == 7)
    }

    private func credentials(vendor: String? = nil) -> APICredentials {
        APICredentials(
            keyID: "KEY123",
            issuerID: "issuer-demo",
            privateKeyPEM: key.pemRepresentation,
            vendorNumber: vendor
        )
    }

    private func enqueueHappyReviews(on transport: ScriptedTransport) async {
        await transport.enqueue(jsonExchange(pathContains: "/v1/apps?", body: appsPage(next: nil, ids: ["1001", "1002"])))
        await transport.enqueue(jsonExchange(pathContains: "/v1/apps/1001/customerReviews", body: reviewsPage(next: nil, ids: ["rev-1"])))
        await transport.enqueue(jsonExchange(pathContains: "/v1/apps/1002/customerReviews", body: reviewsPage(next: nil, ids: ["rev-2"])))
    }

    private func jsonExchange(pathContains: String, body: String) -> ScriptedTransport.Exchange {
        ScriptedTransport.Exchange(
            matcher: { request in
                request.url?.absoluteString.contains(pathContains) == true
            },
            response: HTTPResponse(statusCode: 200, headers: ["Content-Type": "application/json"], body: Data(body.utf8))
        )
    }

    private func statusExchange(pathContains: String, status: Int) -> ScriptedTransport.Exchange {
        ScriptedTransport.Exchange(
            matcher: { $0.url?.absoluteString.contains(pathContains) == true },
            response: HTTPResponse(statusCode: status, headers: [:], body: Data())
        )
    }

    private func appsPage(next: String?, ids: [String]) -> String {
        let data = ids.map { id in
            """
            {"type":"apps","id":"\(id)","attributes":{"name":"App \(id)","bundleId":"com.example.\(id)","sku":"sku-\(id)"}}
            """
        }.joined(separator: ",")
        let nextJSON = next.map { "\"\($0)\"" } ?? "null"
        return "{\"data\":[\(data)],\"links\":{\"next\":\(nextJSON)}}"
    }

    private func reviewsPage(next: String?, ids: [String]) -> String {
        let data = ids.map { id in
            """
            {"type":"customerReviews","id":"\(id)","attributes":{"rating":4,"title":"Title \(id)","body":"Body \(id)","reviewerNickname":"reader","createdDate":"2026-12-29T18:00:00Z","territory":"US"},"relationships":{"response":{"data":null}}}
            """
        }.joined(separator: ",")
        let nextJSON = next.map { "\"\($0)\"" } ?? "null"
        return "{\"data\":[\(data)],\"links\":{\"next\":\(nextJSON)}}"
    }

    private func decodeJSON(_ part: String) throws -> [String: Any] {
        var padded = part.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while padded.count % 4 != 0 { padded.append("=") }
        let data = Data(base64Encoded: padded) ?? Data()
        return try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
    }
}

private struct StaticLiveProvider: DataProvider {
    var snapshot: Snapshot
    func fetchSnapshot() async throws -> Snapshot { snapshot }
}

private actor MutableLiveProvider: DataProvider {
    var snapshot: Snapshot
    init(snapshot: Snapshot) { self.snapshot = snapshot }
    func replace(_ snapshot: Snapshot) { self.snapshot = snapshot }
    func fetchSnapshot() async throws -> Snapshot { snapshot }
}

private struct FailingProvider: DataProvider {
    func fetchSnapshot() async throws -> Snapshot { throw StarboardError.offline }
}

private extension Snapshot {
    func replacing(reviews: [Review]) -> Snapshot {
        var copy = self
        copy.reviews = reviews
        return copy
    }
}
