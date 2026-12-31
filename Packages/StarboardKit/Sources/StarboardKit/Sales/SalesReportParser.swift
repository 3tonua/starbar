import Foundation

public struct SalesReportRow: Hashable, Sendable {
    public var sku: String
    public var title: String
    public var productType: String
    public var units: Decimal
    public var proceedsPerUnit: Decimal
    public var appleIdentifier: String
    public var parentIdentifier: String
    public var proceedsCurrency: CurrencyCode
    public var beginDate: CalendarDay
}

public enum SalesReportParser {
    public static let requiredColumns = [
        "SKU",
        "Product Type Identifier",
        "Units",
        "Developer Proceeds",
        "Apple Identifier",
        "Currency of Proceeds",
        "Begin Date",
    ]

    public static func parse(_ data: Data) throws -> [SalesReportRow] {
        let textData = try Gzip.decompress(data)
        guard let text = String(data: textData, encoding: .utf8) ?? String(data: textData, encoding: .isoLatin1) else {
            throw StarboardError.decodingFailed
        }
        let lines = text.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.isEmpty }
        guard let headerLine = lines.first else { throw StarboardError.decodingFailed }
        let headers = headerLine.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        let index = Dictionary(uniqueKeysWithValues: headers.enumerated().map { ($0.element, $0.offset) })
        for column in requiredColumns where index[column] == nil {
            throw StarboardError.decodingFailed
        }

        return try lines.dropFirst().map { line in
            let columns = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            func value(_ name: String) -> String {
                guard let offset = index[name], offset < columns.count else { return "" }
                return columns[offset]
            }
            guard let units = Decimal(string: value("Units"), locale: Locale(identifier: "en_US_POSIX")),
                  let proceeds = Decimal(string: value("Developer Proceeds"), locale: Locale(identifier: "en_US_POSIX")),
                  let day = parseDay(value("Begin Date"))
            else {
                throw StarboardError.decodingFailed
            }
            return SalesReportRow(
                sku: value("SKU"),
                title: value("Title"),
                productType: value("Product Type Identifier"),
                units: units,
                proceedsPerUnit: proceeds,
                appleIdentifier: value("Apple Identifier"),
                parentIdentifier: value("Parent Identifier"),
                proceedsCurrency: CurrencyCode(value("Currency of Proceeds")),
                beginDate: day
            )
        }
    }

    public static func dailyRecords(rows: [SalesReportRow], apps: [StoreApp], day: CalendarDay) -> [DailyRecord] {
        var downloads: [AppID: Int] = [:]
        var updates: [AppID: Int] = [:]
        var redownloads: [AppID: Int] = [:]
        var proceeds: [AppID: [CurrencyCode: Decimal]] = [:]

        for app in apps {
            downloads[app.id] = 0
            updates[app.id] = 0
            redownloads[app.id] = 0
            proceeds[app.id] = [:]
        }

        for row in rows where row.beginDate == day {
            guard let app = resolveApp(row: row, apps: apps) else { continue }
            let units = NSDecimalNumber(decimal: row.units).intValue
            switch ProductType.kind(for: row.productType) {
            case .firstTimeDownload:
                downloads[app.id, default: 0] += units
            case .update:
                updates[app.id, default: 0] += units
            case .redownload:
                redownloads[app.id, default: 0] += units
            case .inAppPurchase, .restoredPurchase, .unknown:
                break
            }
            let amount = row.units * row.proceedsPerUnit
            proceeds[app.id, default: [:]][row.proceedsCurrency, default: 0] += amount
        }

        return apps.map { app in
            let money = (proceeds[app.id] ?? [:])
                .map { Money(amount: $0.value, currency: $0.key) }
                .sorted { $0.currency < $1.currency }
            return DailyRecord(
                appID: app.id,
                day: day,
                firstTimeDownloads: downloads[app.id] ?? 0,
                updates: updates[app.id] ?? 0,
                redownloads: redownloads[app.id] ?? 0,
                proceeds: money
            )
        }
    }

    static func resolveApp(row: SalesReportRow, apps: [StoreApp]) -> StoreApp? {
        if let match = apps.first(where: { $0.id.rawValue == row.appleIdentifier }) {
            return match
        }
        if let match = apps.first(where: { !$0.sku.isEmpty && $0.sku == row.sku }) {
            return match
        }
        if !row.parentIdentifier.isEmpty,
           let match = apps.first(where: { $0.sku == row.parentIdentifier }) {
            return match
        }
        return nil
    }

    private static func parseDay(_ raw: String) -> CalendarDay? {
        let parts = raw.split(separator: "/")
        guard parts.count == 3,
              let month = Int(parts[0]),
              let day = Int(parts[1]),
              let year = Int(parts[2])
        else { return nil }
        return CalendarDay(year: year, month: month, day: day)
    }
}
