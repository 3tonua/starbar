import Foundation
import Testing
@testable import StarboardKit

struct ReviewAndImportTests {
    let account = DemoCatalog.accountID

    @Test func reviewsDeduplicateByAccountAppAndIDKeepingEdits() {
        let original = DemoCatalog.snapshot(scenario: .healthy).reviews[0]
        var edited = original
        edited.title = "Search misses tags after edit"
        edited.updatedAt = original.updatedAt.addingTimeInterval(3600)
        let duplicate = original

        let merged = ReviewDeduper.deduplicate([original, duplicate, edited])
        #expect(merged.filter { $0.id == original.id }.count == 1)
        #expect(merged.first { $0.id == original.id }?.title == "Search misses tags after edit")
    }

    @Test func unreadAndUnansweredFiltersAreIndependent() async {
        let client = StarboardClient(
            provider: DemoProvider(scenario: .healthy),
            storage: MemoryStorage(),
            clock: DemoCatalog.clock
        )
        await client.refresh()
        let all = await client.reviews(
            ReviewQuery(accountID: account, selection: .all, filter: .all, unreadKeys: [])
        )
        #expect(all.reviews.count == 7)
        #expect(all.unreadCount == 7)

        let first = all.reviews[0]
        await client.markRead(first.key)
        let unread = await client.reviews(
            ReviewQuery(accountID: account, selection: .all, filter: .unread, unreadKeys: [])
        )
        let unanswered = await client.reviews(
            ReviewQuery(accountID: account, selection: .all, filter: .unanswered, unreadKeys: [])
        )
        #expect(unread.reviews.contains { $0.id == first.id } == false)
        #expect(unread.unreadCount == 6)
        #expect(unanswered.reviews.allSatisfy { !$0.hasResponse })
        #expect(unanswered.reviews.contains { $0.hasResponse } == false)
    }

    @Test func demoRefreshAddsOneReviewWithoutDuplicates() async {
        let provider = DemoProvider(scenario: .healthy)
        let client = StarboardClient(provider: provider, storage: MemoryStorage(), clock: DemoCatalog.clock)
        await client.refresh()
        let first = await client.reviews(
            ReviewQuery(accountID: account, selection: .all, filter: .all, unreadKeys: [])
        )
        await client.refresh()
        let second = await client.reviews(
            ReviewQuery(accountID: account, selection: .all, filter: .all, unreadKeys: [])
        )
        await client.refresh()
        let third = await client.reviews(
            ReviewQuery(accountID: account, selection: .all, filter: .all, unreadKeys: [])
        )
        #expect(first.reviews.count == 7)
        #expect(second.reviews.count == 8)
        #expect(third.reviews.count == 8)
        #expect(Set(third.reviews.map(\.id)).count == 8)
    }

    @Test func reimportingDailyRecordsDoesNotDoubleTotals() async {
        let storage = MemoryStorage()
        let provider = DemoProvider(scenario: .healthy)
        let client = StarboardClient(provider: provider, storage: storage, clock: DemoCatalog.clock)
        await client.refresh()
        let first = await client.summary(
            SummaryQuery(accountID: account, selection: .all, period: .last7Days)
        )
        await client.refresh()
        let second = await client.summary(
            SummaryQuery(accountID: account, selection: .all, period: .last7Days)
        )
        #expect(first.downloads.downloads == second.downloads.downloads)
        #expect(first.proceeds.proceedsByCurrency == second.proceeds.proceedsByCurrency)
        let snapshot = await client.snapshot
        #expect(snapshot?.dailyRecords.count == 120)
    }

    @Test func offlineRefreshKeepsLastSnapshot() async {
        let storage = MemoryStorage()
        let healthy = DemoCatalog.snapshot(scenario: .healthy)
        try? await storage.save(StoredState(snapshot: healthy))

        let client = StarboardClient(
            provider: DemoProvider(scenario: .offline),
            storage: storage,
            clock: DemoCatalog.clock
        )
        await client.loadFromStorage()
        let result = await client.refresh()
        #expect(result == .failure(.offline))
        let snapshot = await client.snapshot
        #expect(snapshot?.reviews.count == 7)
        let summary = await client.summary(
            SummaryQuery(accountID: account, selection: .all, period: .last7Days)
        )
        #expect(summary.freshness.isStale)
        #expect(summary.downloads.downloads != nil)
    }

    @Test func permissionLimitedSalesDoNotHideReviews() async {
        let client = StarboardClient(
            provider: DemoProvider(scenario: .permissionLimited),
            storage: MemoryStorage(),
            clock: DemoCatalog.clock
        )
        await client.refresh()
        let reviews = await client.reviews(
            ReviewQuery(accountID: account, selection: .all, filter: .all, unreadKeys: [])
        )
        let summary = await client.summary(
            SummaryQuery(accountID: account, selection: .all, period: .last7Days)
        )
        #expect(reviews.reviews.isEmpty == false)
        #expect(summary.salesAccess == .permissionDenied)
        #expect(summary.downloads.downloads == nil)
        #expect(summary.downloads.coverage.status == .missing)
    }

    @Test func emptyScenarioHasNoMeasuredZeroDisguise() async {
        let client = StarboardClient(
            provider: DemoProvider(scenario: .empty),
            storage: MemoryStorage(),
            clock: DemoCatalog.clock
        )
        await client.refresh()
        let summary = await client.summary(
            SummaryQuery(accountID: account, selection: .all, period: .last7Days)
        )
        let reviews = await client.reviews(
            ReviewQuery(accountID: account, selection: .all, filter: .all, unreadKeys: [])
        )
        #expect(reviews.reviews.isEmpty)
        #expect(summary.downloads.downloads == nil)
        #expect(summary.proceeds.proceedsByCurrency.isEmpty)
    }

    @Test func delayedScenarioReportsEarlierDataThroughDate() async {
        let client = StarboardClient(
            provider: DemoProvider(scenario: .delayed),
            storage: MemoryStorage(),
            clock: DemoCatalog.clock
        )
        await client.refresh()
        let summary = await client.summary(
            SummaryQuery(accountID: account, selection: .all, period: .last7Days)
        )
        #expect(summary.freshness.dataThrough == DemoCatalog.healthyDataThrough.adding(days: -3))
        #expect(summary.freshness.fetchedAt != nil)
        #expect(summary.range.end == DemoCatalog.healthyDataThrough.adding(days: -3))
    }
}
