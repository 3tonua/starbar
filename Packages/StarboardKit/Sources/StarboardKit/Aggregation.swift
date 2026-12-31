import Foundation

enum Aggregation {
    static func selectedApps(in snapshot: Snapshot, selection: AppSelection) -> [StoreApp] {
        snapshot.apps.filter { selection.includes($0.id) }
    }

    static func records(
        in snapshot: Snapshot,
        selection: AppSelection,
        range: DateRange
    ) -> [DailyRecord] {
        snapshot.dailyRecords.filter { record in
            selection.includes(record.appID) && record.day >= range.start && record.day <= range.end
        }
    }

    static func coverage(
        snapshot: Snapshot,
        selection: AppSelection,
        range: DateRange
    ) -> Coverage {
        let apps = selectedApps(in: snapshot, selection: selection)
        let requested = apps.count * range.dayCount
        guard requested > 0 else {
            return Coverage(status: .missing, measuredAppDays: 0, missingAppDays: 0, requestedAppDays: 0)
        }

        var measured = 0
        for app in apps {
            for day in range.days {
                if let record = snapshot.dailyRecords.first(where: { $0.appID == app.id && $0.day == day }),
                   record.isMeasured {
                    measured += 1
                }
            }
        }
        let missing = requested - measured
        let status: CoverageStatus
        if measured == 0 {
            status = .missing
        } else if missing == 0 {
            status = .complete
        } else {
            status = .partial
        }
        return Coverage(
            status: status,
            measuredAppDays: measured,
            missingAppDays: missing,
            requestedAppDays: requested
        )
    }

    static func downloadTotal(
        snapshot: Snapshot,
        selection: AppSelection,
        range: DateRange
    ) -> (value: Int?, coverage: Coverage) {
        let coverage = coverage(snapshot: snapshot, selection: selection, range: range)
        let measured = records(in: snapshot, selection: selection, range: range).compactMap(\.firstTimeDownloads)
        if measured.isEmpty {
            return (nil, coverage)
        }
        return (measured.reduce(0, +), coverage)
    }

    /// Sums proceeds per currency. Unlike currencies stay separate.
    static func proceedsTotal(
        snapshot: Snapshot,
        selection: AppSelection,
        range: DateRange,
        currency: CurrencyCode?
    ) -> (values: [CurrencyCode: Decimal], coverage: Coverage) {
        let coverage = coverage(snapshot: snapshot, selection: selection, range: range)
        var totals: [CurrencyCode: Decimal] = [:]
        var sawMeasured = false
        for record in records(in: snapshot, selection: selection, range: range) {
            guard let proceeds = record.proceeds else { continue }
            sawMeasured = true
            for money in proceeds {
                if let currency, money.currency != currency { continue }
                totals[money.currency, default: 0] += money.amount
            }
        }
        if !sawMeasured {
            return ([:], coverage)
        }
        return (totals, coverage)
    }

    static func comparison(current: Decimal?, previous: Decimal?, currentCoverage: Coverage, previousCoverage: Coverage) -> PeriodComparison? {
        guard let current else { return nil }
        let previousValue = previous ?? 0
        let comparable = currentCoverage.status == .complete && previousCoverage.status == .complete
        let baselineIsZero = previousValue == 0
        let relative: Decimal?
        if baselineIsZero || !comparable {
            relative = nil
        } else {
            relative = (current - previousValue) / previousValue
        }
        return PeriodComparison(
            current: current,
            previous: previousValue,
            absoluteChange: current - previousValue,
            relativeChange: relative,
            baselineIsZero: baselineIsZero,
            comparable: comparable
        )
    }

    static func seriesPoints(
        snapshot: Snapshot,
        selection: AppSelection,
        range: DateRange,
        metric: MetricKind,
        currency: CurrencyCode?
    ) -> (points: [SeriesPoint], coverage: Coverage, currency: CurrencyCode?) {
        let coverage = coverage(snapshot: snapshot, selection: selection, range: range)
        let apps = selectedApps(in: snapshot, selection: selection)
        var resolvedCurrency = currency
        if metric == .estimatedProceeds, resolvedCurrency == nil {
            resolvedCurrency = dominantCurrency(snapshot: snapshot, selection: selection, range: range)
        }

        let points: [SeriesPoint] = range.days.map { day in
            var measured = false
            var total: Decimal = 0
            for app in apps {
                guard let record = snapshot.dailyRecords.first(where: { $0.appID == app.id && $0.day == day }) else {
                    continue
                }
                switch metric {
                case .firstTimeDownloads:
                    if let downloads = record.firstTimeDownloads {
                        measured = true
                        total += Decimal(downloads)
                    }
                case .estimatedProceeds:
                    if let proceeds = record.proceeds {
                        measured = true
                        if let resolvedCurrency {
                            total += proceeds.first(where: { $0.currency == resolvedCurrency })?.amount ?? 0
                        }
                    }
                }
            }
            return SeriesPoint(
                day: day,
                value: measured ? total : nil,
                currency: metric == .estimatedProceeds ? resolvedCurrency : nil
            )
        }
        return (points, coverage, resolvedCurrency)
    }

    static func dominantCurrency(
        snapshot: Snapshot,
        selection: AppSelection,
        range: DateRange
    ) -> CurrencyCode? {
        let totals = proceedsTotal(snapshot: snapshot, selection: selection, range: range, currency: nil).values
        return totals.max { lhs, rhs in
            if lhs.value == rhs.value { return lhs.key > rhs.key }
            return lhs.value < rhs.value
        }?.key
    }

    static func freshness(snapshot: Snapshot?, source: DataSource, isStale: Bool) -> Freshness {
        Freshness(
            dataThrough: snapshot?.dataThrough,
            fetchedAt: snapshot?.fetchedAt,
            source: snapshot?.source ?? source,
            isStale: isStale
        )
    }
}

enum ReviewDeduper {
    /// Keeps the newest version of each account/app/review ID.
    static func deduplicate(_ reviews: [Review]) -> [Review] {
        var latest: [ReviewKey: Review] = [:]
        for review in reviews {
            if let existing = latest[review.key] {
                if review.updatedAt >= existing.updatedAt {
                    latest[review.key] = review
                }
            } else {
                latest[review.key] = review
            }
        }
        return latest.values.sorted { lhs, rhs in
            if lhs.createdAt == rhs.createdAt {
                return lhs.id.rawValue > rhs.id.rawValue
            }
            return lhs.createdAt > rhs.createdAt
        }
    }

    /// Reimport replaces matching days instead of adding them again.
    static func mergeDailyRecords(existing: [DailyRecord], incoming: [DailyRecord]) -> [DailyRecord] {
        var map: [String: DailyRecord] = [:]
        for record in existing {
            map[key(record)] = record
        }
        for record in incoming {
            map[key(record)] = record
        }
        return map.values.sorted { lhs, rhs in
            if lhs.day == rhs.day { return lhs.appID.rawValue < rhs.appID.rawValue }
            return lhs.day < rhs.day
        }
    }

    private static func key(_ record: DailyRecord) -> String {
        "\(record.appID.rawValue)|\(record.day.description)"
    }
}
