import Foundation

enum AnalyticsParser {
    static func parseDiscovery(_ data: Data, fallbackAppID: AppID) throws -> [AnalyticsFact] {
        let rows = try table(data)
        return rows.compactMap { row in
            guard let day = parseDay(row["Date"] ?? "") else { return nil }
            let appID = appID(from: row, fallback: fallbackAppID)
            let counts = intValue(row["Counts"])
            var fact = AnalyticsFact(
                appID: appID,
                day: day,
                territory: normalized(row["Territory"]),
                source: normalized(row["Source Type"])
            )
            switch (row["Event"] ?? "").lowercased() {
            case "impression":
                fact.impressions = counts
            case "page view":
                if (row["Page Type"] ?? "").lowercased() == "product page" {
                    fact.productPageViews = counts
                }
            case "tap":
                fact.taps = counts
            default:
                break
            }
            return fact
        }
    }

    static func parseDownloads(_ data: Data, fallbackAppID: AppID) throws -> [AnalyticsFact] {
        let rows = try table(data)
        return rows.compactMap { row in
            guard let day = parseDay(row["Date"] ?? "") else { return nil }
            let counts = intValue(row["Counts"])
            var fact = AnalyticsFact(
                appID: appID(from: row, fallback: fallbackAppID),
                day: day,
                territory: normalized(row["Territory"]),
                source: normalized(row["Source Type"])
            )
            switch (row["Download Type"] ?? "").lowercased() {
            case "first-time download", "first-time downloads":
                fact.firstTimeDownloads = counts
            case "redownload", "redownloads":
                fact.redownloads = counts
            case "manual update", "auto-update", "update", "updates":
                fact.updates = counts
            default:
                break
            }
            return fact
        }
    }

    static func merge(_ facts: [AnalyticsFact]) -> [AnalyticsFact] {
        var map: [String: AnalyticsFact] = [:]
        for fact in facts {
            let key = "\(fact.appID.rawValue)|\(fact.day.description)|\(fact.territory)|\(fact.source)"
            if var existing = map[key] {
                existing.impressions += fact.impressions
                existing.productPageViews += fact.productPageViews
                existing.taps += fact.taps
                existing.firstTimeDownloads += fact.firstTimeDownloads
                existing.redownloads += fact.redownloads
                existing.updates += fact.updates
                map[key] = existing
            } else {
                map[key] = fact
            }
        }
        return map.values.sorted { lhs, rhs in
            if lhs.day != rhs.day { return lhs.day < rhs.day }
            if lhs.appID.rawValue != rhs.appID.rawValue { return lhs.appID.rawValue < rhs.appID.rawValue }
            if lhs.territory != rhs.territory { return lhs.territory < rhs.territory }
            return lhs.source < rhs.source
        }
    }

    private static func table(_ data: Data) throws -> [[String: String]] {
        let textData = try Gzip.decompress(data)
        guard let text = String(data: textData, encoding: .utf8) ?? String(data: textData, encoding: .isoLatin1) else {
            throw StarboardError.decodingFailed
        }
        let lines = text.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.isEmpty }
        guard let headerLine = lines.first else { throw StarboardError.decodingFailed }
        let delimiter: Character = headerLine.contains("\t") ? "\t" : ","
        let headers = split(headerLine, delimiter: delimiter)
        guard headers.contains("Date"), headers.contains("Counts") else {
            throw StarboardError.decodingFailed
        }
        return lines.dropFirst().map { line in
            let columns = split(line, delimiter: delimiter)
            var row: [String: String] = [:]
            for (index, header) in headers.enumerated() where index < columns.count {
                row[header] = columns[index]
            }
            return row
        }
    }

    private static func split(_ line: String, delimiter: Character) -> [String] {
        line.split(separator: delimiter, omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private static func appID(from row: [String: String], fallback: AppID) -> AppID {
        if let raw = row["App Apple Identifier"], !raw.isEmpty {
            return AppID(raw)
        }
        return fallback
    }

    private static func parseDay(_ raw: String) -> CalendarDay? {
        let iso = raw.split(separator: "-")
        if iso.count == 3, let year = Int(iso[0]), let month = Int(iso[1]), let day = Int(iso[2]) {
            return CalendarDay(year: year, month: month, day: day)
        }
        let slash = raw.split(separator: "/")
        if slash.count == 3, let month = Int(slash[0]), let day = Int(slash[1]), let year = Int(slash[2]) {
            return CalendarDay(year: year, month: month, day: day)
        }
        return nil
    }

    private static func intValue(_ raw: String?) -> Int {
        Int(raw ?? "") ?? 0
    }

    private static func normalized(_ raw: String?) -> String {
        let value = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "Unknown" : value
    }
}
