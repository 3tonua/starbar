import Foundation
import Testing
@testable import StarboardKit

struct AggregationTests {
    let account = DemoCatalog.accountID
    let clock = DemoCatalog.clock

    @Test func multiAppDownloadsSumIndependentlyOfUpdates() async {
        let client = await makeClient(scenario: .healthy)
        let summary = await client.summary(
            SummaryQuery(accountID: account, selection: .all, period: .last7Days)
        )
        let harbor = await client.summary(
            SummaryQuery(accountID: account, selection: .app(DemoCatalog.harborNotes.id), period: .last7Days)
        )
        let tide = await client.summary(
            SummaryQuery(accountID: account, selection: .app(DemoCatalog.tideClock.id), period: .last7Days)
        )

        #expect(summary.downloads.coverage.status == .complete)
        #expect(summary.downloads.downloads == (harbor.downloads.downloads ?? 0) + (tide.downloads.downloads ?? 0))
        #expect((summary.downloads.downloads ?? 0) > 0)
        #expect(harbor.downloads.downloads != tide.downloads.downloads)
    }

    @Test func equalPeriodsCompareMatchingDayCounts() async {
        let client = await makeClient(scenario: .healthy)
        let summary = await client.summary(
            SummaryQuery(accountID: account, selection: .all, period: .last7Days)
        )
        #expect(summary.range.dayCount == 7)
        #expect(summary.previousRange.dayCount == 7)
        #expect(summary.previousRange.end == summary.range.start.adding(days: -1))
        #expect(summary.downloads.comparison?.comparable == true)
        #expect(summary.downloads.comparison?.relativeChange != nil)
    }

    @Test func missingDaysAreNotTreatedAsZero() async {
        var snapshot = DemoCatalog.snapshot(scenario: .healthy)
        let missingDay = DemoCatalog.healthyDataThrough.adding(days: -1)
        snapshot.dailyRecords.removeAll { $0.day == missingDay }

        let client = StarboardClient(
            provider: StaticProvider(snapshot: snapshot),
            storage: MemoryStorage(),
            clock: clock
        )
        await client.refresh()
        let series = await client.series(
            SeriesQuery(accountID: account, selection: .all, period: .last7Days, metric: .firstTimeDownloads)
        )
        let summary = await client.summary(
            SummaryQuery(accountID: account, selection: .all, period: .last7Days)
        )

        #expect(summary.downloads.coverage.status == .partial)
        #expect(series.points.contains { $0.day == missingDay && $0.value == nil })

        let healthy = await makeClient(scenario: .healthy)
        let healthySeries = await healthy.series(
            SeriesQuery(
                accountID: account,
                selection: .app(DemoCatalog.harborNotes.id),
                period: .last30Days,
                metric: .firstTimeDownloads
            )
        )
        #expect(healthySeries.points.contains { $0.value == 0 })
        #expect(healthySeries.coverage.status == .complete)
        #expect(healthySeries.points.contains { $0.value == nil } == false)
    }

    @Test func unlikeCurrenciesStaySeparate() async {
        let client = await makeClient(scenario: .healthy)
        let summary = await client.summary(
            SummaryQuery(accountID: account, selection: .all, period: .last7Days)
        )
        #expect(summary.proceeds.proceedsByCurrency[CurrencyCode("USD")] != nil)
        #expect(summary.proceeds.proceedsByCurrency[CurrencyCode("EUR")] != nil)
        #expect(summary.proceeds.comparison == nil)

        let series = await client.series(
            SeriesQuery(accountID: account, selection: .all, period: .last7Days, metric: .estimatedProceeds)
        )
        #expect(series.currency == CurrencyCode("USD") || series.currency == CurrencyCode("EUR"))
        #expect(series.points.allSatisfy { $0.currency == series.currency })
    }

    @Test func refundsReduceProceedsWithoutChangingDownloads() async {
        let through = DemoCatalog.healthyDataThrough
        let records = DemoCatalog.dailyRecords(through: through)
        let refundDay = through.adding(days: -59 + 21)
        let harborRefund = records.first { $0.appID == DemoCatalog.harborNotes.id && $0.day == refundDay }
        let harborNormal = records.first { $0.appID == DemoCatalog.harborNotes.id && $0.day == through.adding(days: -59 + 20) }
        let refundAmount = harborRefund?.proceeds?.first?.amount ?? 0
        let downloads = harborRefund?.firstTimeDownloads ?? 0
        let expectedWithoutRefund = Decimal(downloads) * Decimal(string: "1.40")!
        #expect(refundAmount < expectedWithoutRefund)
        #expect(harborNormal?.firstTimeDownloads != nil)
    }

    @Test func zeroBaselineDoesNotDivide() {
        let comparison = Aggregation.comparison(
            current: 12,
            previous: 0,
            currentCoverage: Coverage(status: .complete, measuredAppDays: 7, missingAppDays: 0, requestedAppDays: 7),
            previousCoverage: Coverage(status: .complete, measuredAppDays: 7, missingAppDays: 0, requestedAppDays: 7)
        )
        #expect(comparison?.baselineIsZero == true)
        #expect(comparison?.relativeChange == nil)
        #expect(comparison?.absoluteChange == 12)
    }

    @Test func thirtyDayPeriodUsesThirtyReportingDays() async {
        let client = await makeClient(scenario: .healthy)
        let summary = await client.summary(
            SummaryQuery(accountID: account, selection: .all, period: .last30Days)
        )
        #expect(summary.range.dayCount == 30)
        #expect(summary.range.end == DemoCatalog.healthyDataThrough)
    }

    private func makeClient(scenario: DemoScenario) async -> StarboardClient {
        let client = StarboardClient(
            provider: DemoProvider(scenario: scenario),
            storage: MemoryStorage(),
            clock: clock
        )
        await client.refresh()
        return client
    }
}

private struct StaticProvider: DataProvider {
    var snapshot: Snapshot
    func fetchSnapshot() async throws -> Snapshot { snapshot }
}
