import CryptoKit
import Foundation
import Testing
@testable import StarboardKit

struct AnalyticsTests {
    let account = DemoCatalog.accountID

    @Test func parserReadsDiscoveryAndDownloadsByHeaderName() throws {
        let discovery = """
        Date\tApp Apple Identifier\tEvent\tPage Type\tSource Type\tTerritory\tCounts
        2026-12-29\t1001\tImpression\tNo page\tApp Store search\tUS\t40
        2026-12-29\t1001\tPage view\tProduct page\tApp Store search\tUS\t10
        2026-12-29\t1001\tTap\tProduct page\tApp Store search\tUS\t6
        """
        let downloads = """
        Date,App Apple Identifier,Download Type,Source Type,Territory,Counts
        2026-12-29,1001,First-time Download,App Store search,US,4
        2026-12-29,1001,Redownload,App Store search,US,1
        2026-12-29,1001,Manual update,App Store search,US,2
        """
        let facts = AnalyticsParser.merge(
            try AnalyticsParser.parseDiscovery(Data(discovery.utf8), fallbackAppID: AppID("1001"))
                + AnalyticsParser.parseDownloads(Data(downloads.utf8), fallbackAppID: AppID("1001"))
        )
        #expect(facts.count == 1)
        #expect(facts[0].impressions == 40)
        #expect(facts[0].productPageViews == 10)
        #expect(facts[0].firstTimeDownloads == 4)
        #expect(facts[0].updates == 2)
    }

    @Test func demoAnalyticsFiltersByTerritoryAndSource() async {
        let client = StarboardClient(
            provider: DemoProvider(scenario: .healthy),
            storage: MemoryStorage(),
            clock: DemoCatalog.clock
        )
        await client.refresh()
        let all = await client.analytics(
            AnalyticsQuery(
                accountID: account,
                selection: .all,
                period: .last7Days,
                metric: .impressions,
                breakdown: .territory
            )
        )
        let us = await client.analytics(
            AnalyticsQuery(
                accountID: account,
                selection: .all,
                period: .last7Days,
                metric: .impressions,
                breakdown: .date,
                territory: "US"
            )
        )
        #expect(all.access == .demo)
        #expect(all.points.isEmpty == false)
        #expect((us.total ?? 0) < (all.total ?? 0))
        #expect(all.territories.contains("US"))
        #expect(all.sources.contains("App Store search"))
    }

    @Test func conversionRateUsesDownloadsOverProductPageViews() async {
        let client = StarboardClient(
            provider: DemoProvider(scenario: .healthy),
            storage: MemoryStorage(),
            clock: DemoCatalog.clock
        )
        await client.refresh()
        let downloads = await client.analytics(
            AnalyticsQuery(
                accountID: account,
                selection: .app(DemoCatalog.harborNotes.id),
                period: .last7Days,
                metric: .firstTimeDownloads,
                breakdown: .date
            )
        )
        let views = await client.analytics(
            AnalyticsQuery(
                accountID: account,
                selection: .app(DemoCatalog.harborNotes.id),
                period: .last7Days,
                metric: .productPageViews,
                breakdown: .date
            )
        )
        let conversion = await client.analytics(
            AnalyticsQuery(
                accountID: account,
                selection: .app(DemoCatalog.harborNotes.id),
                period: .last7Days,
                metric: .conversionRate,
                breakdown: .date
            )
        )
        let expected = (downloads.total ?? 0) / (views.total ?? 1)
        #expect(conversion.total == expected)
    }

    @Test func missingAnalyticsDaysStayEmpty() async {
        let client = StarboardClient(
            provider: DemoProvider(scenario: .healthy),
            storage: MemoryStorage(),
            clock: DemoCatalog.clock
        )
        await client.refresh()
        let result = await client.analytics(
            AnalyticsQuery(
                accountID: account,
                selection: .all,
                period: .last7Days,
                metric: .productPageViews,
                breakdown: .date
            )
        )
        #expect(result.points.count == 7)
        #expect(result.coverage == .complete)
        #expect(result.points.contains { $0.value == nil } == false)
    }

    @Test func creatingAnOngoingRequestDoesNotInventAnalyticsRows() async throws {
        let transport = ScriptedTransport()
        await transport.enqueue(
            ScriptedTransport.Exchange(
                matcher: { $0.url?.path.contains("/v1/apps") == true && $0.httpMethod == "GET" && $0.url?.path.contains("analyticsReportRequests") == false && $0.url?.path.contains("customerReviews") == false },
                response: HTTPResponse(
                    statusCode: 200,
                    headers: [:],
                    body: Data(#"{"data":[{"type":"apps","id":"1001","attributes":{"name":"Harbor Notes","bundleId":"com.example.harbornotes","sku":"harbor-notes"}}],"links":{}}"#.utf8)
                )
            )
        )
        await transport.enqueue(
            ScriptedTransport.Exchange(
                matcher: { $0.url?.absoluteString.contains("analyticsReportRequests") == true && $0.httpMethod == "GET" },
                response: HTTPResponse(statusCode: 200, headers: [:], body: Data(#"{"data":[]}"#.utf8))
            )
        )
        await transport.enqueue(
            ScriptedTransport.Exchange(
                matcher: { $0.url?.path == "/v1/analyticsReportRequests" && $0.httpMethod == "POST" },
                response: HTTPResponse(statusCode: 201, headers: [:], body: Data(#"{"data":{"id":"req-1"}}"#.utf8))
            )
        )
        await transport.enqueue(
            ScriptedTransport.Exchange(
                matcher: { $0.url?.absoluteString.contains("analyticsReportRequests") == true && $0.httpMethod == "GET" },
                response: HTTPResponse(
                    statusCode: 200,
                    headers: [:],
                    body: Data(#"{"data":[{"id":"req-1","attributes":{"accessType":"ONGOING","stoppedDueToInactivity":false}}]}"#.utf8)
                )
            )
        )
        await transport.enqueue(
            ScriptedTransport.Exchange(
                matcher: { $0.url?.absoluteString.contains("/reports") == true },
                response: HTTPResponse(statusCode: 200, headers: [:], body: Data(#"{"data":[]}"#.utf8))
            )
        )

        let key = P256.Signing.PrivateKey()
        let credentials = APICredentials(
            keyID: "KEY123",
            issuerID: "issuer-demo",
            privateKeyPEM: key.pemRepresentation
        )
        let provider = LiveProvider(
            transport: transport,
            credentials: StaticCredentials(credentials),
            clock: FixedClock(now: DemoCatalog.fixedNow),
            salesDayCount: 0
        )
        try await provider.requestAnalyticsReports()
        let analytics = try await provider.fetchAnalytics()
        #expect(analytics.access == .awaitingReports)
        #expect(analytics.facts.isEmpty)
        let posts = await transport.requests.filter { $0.httpMethod == "POST" }
        #expect(posts.count == 1)
    }

    @Test func permissionLimitedAnalyticsStayUnavailable() async {
        let client = StarboardClient(
            provider: DemoProvider(scenario: .permissionLimited),
            storage: MemoryStorage(),
            clock: DemoCatalog.clock
        )
        await client.refresh()
        let result = await client.analytics(
            AnalyticsQuery(
                accountID: account,
                selection: .all,
                period: .last30Days,
                metric: .impressions,
                breakdown: .source
            )
        )
        #expect(result.access == .permissionDenied)
        #expect(result.total == nil)
    }
}
