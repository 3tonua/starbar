import Foundation
import Testing
@testable import StarboardKit

struct StorageTests {
    @Test func fileStorageRoundTripKeepsUnreadAndSnapshot() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("starboardkit-storage-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let storage = FileStorage(directory: directory)
        let snapshot = DemoCatalog.snapshot(scenario: .healthy)
        let read = snapshot.reviews[0].key
        try await storage.save(StoredState(snapshot: snapshot, readKeys: [read]))

        let loaded = try await storage.load()
        #expect(loaded.snapshot?.apps.count == 2)
        #expect(loaded.snapshot?.dailyRecords.count == 120)
        #expect(loaded.readKeys.contains(read))
        #expect(loaded.snapshot?.reviews.count == 7)
    }

    @Test func reportingDayUsesPacificCalendar() {
        var parts = DateComponents()
        parts.year = 2026
        parts.month = 3
        parts.day = 8
        parts.hour = 1
        parts.timeZone = TimeZone(identifier: "America/Los_Angeles")
        let dstMorning = ReportingCalendar.calendar.date(from: parts)!
        #expect(CalendarDay(dstMorning).description == "2026-03-08")

        let next = CalendarDay(dstMorning).adding(days: 1)
        #expect(next.description == "2026-03-09")
    }
}
