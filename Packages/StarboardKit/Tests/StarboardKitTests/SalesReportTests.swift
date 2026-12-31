import Foundation
import Testing
@testable import StarboardKit

struct SalesReportTests {
    let harbor = StoreApp(id: AppID("1001"), name: "Harbor Notes", bundleID: "com.example.harbornotes", sku: "harbor-notes")
    let tide = StoreApp(id: AppID("1002"), name: "Tide Clock", bundleID: "com.example.tideclock", sku: "tide-clock")

    @Test func parserReadsGzipTSVByHeaderName() throws {
        let tsv = """
        Provider\tSKU\tTitle\tProduct Type Identifier\tUnits\tDeveloper Proceeds\tBegin Date\tApple Identifier\tParent Identifier\tCurrency of Proceeds
        APPLE\tharbor-notes\tHarbor Notes\t1\t4\t1.40\t12/29/2026\t1001\t\tUSD
        APPLE\ttide-clock\tTide Clock\t1F\t2\t0.85\t12/29/2026\t1002\t\tEUR
        """
        let gzipped = try Gzip.compress(Data(tsv.utf8))
        let rows = try SalesReportParser.parse(gzipped)
        #expect(rows.count == 2)
        #expect(rows[0].sku == "harbor-notes")
        #expect(rows[1].proceedsCurrency == CurrencyCode("EUR"))
    }

    @Test func firstTimeDownloadsStaySeparateFromUpdatesAndPurchases() throws {
        let day = CalendarDay(year: 2026, month: 12, day: 29)
        let rows = try SalesReportParser.parse(Data(sampleReport.utf8))
        let records = SalesReportParser.dailyRecords(rows: rows, apps: [harbor, tide], day: day)
        let harborRecord = records.first { $0.appID == harbor.id }
        #expect(harborRecord?.firstTimeDownloads == 3)
        #expect(harborRecord?.updates == 5)
        #expect(harborRecord?.redownloads == 2)
        #expect(harborRecord?.proceeds?.first?.currency == CurrencyCode("USD"))
    }

    @Test func refundsReduceProceedsAndUnlikeCurrenciesStaySeparate() throws {
        let day = CalendarDay(year: 2026, month: 12, day: 29)
        let rows = try SalesReportParser.parse(Data(sampleReport.utf8))
        let records = SalesReportParser.dailyRecords(rows: rows, apps: [harbor, tide], day: day)
        let harborProceeds = records.first { $0.appID == harbor.id }?.proceeds?.first?.amount
        let tideProceeds = records.first { $0.appID == tide.id }?.proceeds?.first?.amount
        #expect(harborProceeds == Decimal(string: "4.90"))
        #expect(tideProceeds == Decimal(string: "1.70"))
        #expect(records.first { $0.appID == harbor.id }?.proceeds?.first?.currency != records.first { $0.appID == tide.id }?.proceeds?.first?.currency)
    }

    @Test func inAppPurchasesMapToTheParentApp() throws {
        let day = CalendarDay(year: 2026, month: 12, day: 29)
        let rows = try SalesReportParser.parse(Data(sampleReport.utf8))
        let records = SalesReportParser.dailyRecords(rows: rows, apps: [harbor, tide], day: day)
        #expect(records.first { $0.appID == harbor.id }?.firstTimeDownloads == 3)
        #expect(records.first { $0.appID == harbor.id }?.proceeds?.first?.amount == Decimal(string: "4.90"))
    }

    @Test func missingColumnsFailDecoding() {
        let broken = "SKU\tUnits\nfoo\t1\n"
        #expect(throws: StarboardError.decodingFailed) {
            try SalesReportParser.parse(Data(broken.utf8))
        }
    }

    @Test func successfulEmptyReportIsAMeasuredZero() throws {
        let day = CalendarDay(year: 2026, month: 12, day: 29)
        let headerOnly = """
        SKU\tProduct Type Identifier\tUnits\tDeveloper Proceeds\tApple Identifier\tCurrency of Proceeds\tBegin Date
        """
        let rows = try SalesReportParser.parse(Data(headerOnly.utf8))
        let records = SalesReportParser.dailyRecords(rows: rows, apps: [harbor], day: day)
        #expect(records.first?.firstTimeDownloads == 0)
        #expect(records.first?.isMeasured == true)
    }

    private var sampleReport: String {
        """
        Provider\tSKU\tTitle\tProduct Type Identifier\tUnits\tDeveloper Proceeds\tBegin Date\tApple Identifier\tParent Identifier\tCurrency of Proceeds
        APPLE\tharbor-notes\tHarbor Notes\t1\t4\t1.40\t12/29/2026\t1001\t\tUSD
        APPLE\tharbor-notes\tHarbor Notes\t1\t-1\t1.40\t12/29/2026\t1001\t\tUSD
        APPLE\tharbor-notes\tHarbor Notes\t7\t5\t0.00\t12/29/2026\t1001\t\tUSD
        APPLE\tharbor-notes\tHarbor Notes\t3\t2\t0.00\t12/29/2026\t1001\t\tUSD
        APPLE\tharbor.pro\tHarbor Pro\tIA1\t1\t0.70\t12/29/2026\t2001\tharbor-notes\tUSD
        APPLE\ttide-clock\tTide Clock\t1F\t2\t0.85\t12/29/2026\t1002\t\tEUR
        """
    }
}
