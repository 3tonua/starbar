import Foundation

enum AnalyticsAggregation {
    static func result(
        snapshot: AnalyticsSnapshot?,
        query: AnalyticsQuery,
        clock: any Clock,
        isStale: Bool
    ) -> AnalyticsResult {
        let end = snapshot?.dataThrough ?? CalendarDay(clock.now).adding(days: -1)
        let range = query.period.range(endingOn: end)
        let freshness = Freshness(
            dataThrough: snapshot?.dataThrough,
            fetchedAt: snapshot?.fetchedAt,
            source: snapshot?.source ?? .cache,
            isStale: isStale
        )
        guard let snapshot else {
            return AnalyticsResult(
                range: range,
                metric: query.metric,
                breakdown: query.breakdown,
                total: nil,
                points: [],
                territories: [],
                sources: [],
                freshness: freshness,
                access: .disconnected,
                coverage: .missing
            )
        }

        let selected = snapshot.facts.filter { fact in
            query.selection.includes(fact.appID)
                && fact.day >= range.start
                && fact.day <= range.end
                && (query.territory == nil || fact.territory == query.territory)
                && (query.source == nil || fact.source == query.source)
        }
        let territories = Array(Set(snapshot.facts.filter { query.selection.includes($0.appID) }.map(\.territory))).sorted()
        let sources = Array(Set(snapshot.facts.filter { query.selection.includes($0.appID) }.map(\.source))).sorted()
        let measuredDays = Set(selected.map(\.day))
        let coverage: CoverageStatus
        if selected.isEmpty {
            coverage = .missing
        } else if measuredDays.count == range.dayCount {
            coverage = .complete
        } else {
            coverage = .partial
        }

        let total = value(for: query.metric, facts: selected)
        let points: [AnalyticsPoint]
        switch query.breakdown {
        case .date:
            points = range.days.map { day in
                let dayFacts = selected.filter { $0.day == day }
                return AnalyticsPoint(
                    key: day.description,
                    day: day,
                    value: dayFacts.isEmpty ? nil : value(for: query.metric, facts: dayFacts)
                )
            }
        case .territory:
            points = grouped(selected, by: \.territory, metric: query.metric)
        case .source:
            points = grouped(selected, by: \.source, metric: query.metric)
        }

        return AnalyticsResult(
            range: range,
            metric: query.metric,
            breakdown: query.breakdown,
            total: selected.isEmpty ? nil : total,
            points: points,
            territories: territories,
            sources: sources,
            freshness: freshness,
            access: snapshot.access,
            coverage: coverage
        )
    }

    static func value(for metric: AnalyticsMetric, facts: [AnalyticsFact]) -> Decimal {
        let impressions = facts.reduce(0) { $0 + $1.impressions }
        let views = facts.reduce(0) { $0 + $1.productPageViews }
        let taps = facts.reduce(0) { $0 + $1.taps }
        let downloads = facts.reduce(0) { $0 + $1.firstTimeDownloads }
        let redownloads = facts.reduce(0) { $0 + $1.redownloads }
        let updates = facts.reduce(0) { $0 + $1.updates }
        switch metric {
        case .impressions: return Decimal(impressions)
        case .productPageViews: return Decimal(views)
        case .taps: return Decimal(taps)
        case .firstTimeDownloads: return Decimal(downloads)
        case .redownloads: return Decimal(redownloads)
        case .updates: return Decimal(updates)
        case .conversionRate:
            guard views > 0 else { return 0 }
            return Decimal(downloads) / Decimal(views)
        }
    }

    private static func grouped(
        _ facts: [AnalyticsFact],
        by keyPath: KeyPath<AnalyticsFact, String>,
        metric: AnalyticsMetric
    ) -> [AnalyticsPoint] {
        let groups = Dictionary(grouping: facts, by: { $0[keyPath: keyPath] })
        return groups.keys.sorted().map { key in
            AnalyticsPoint(key: key, value: value(for: metric, facts: groups[key] ?? []))
        }
        .sorted { lhs, rhs in
            (lhs.value ?? 0) > (rhs.value ?? 0)
        }
    }
}
