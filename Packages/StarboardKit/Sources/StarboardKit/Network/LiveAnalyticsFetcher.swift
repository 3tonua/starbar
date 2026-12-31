import Foundation

struct LiveAnalyticsFetcher: Sendable {
    let client: AppStoreConnectClient
    let segments: AnalyticsSegmentTransport
    let clock: any Clock

    func fetch(accountID: AccountID, apps: [StoreApp]) async throws -> AnalyticsSnapshot {
        var facts: [AnalyticsFact] = []
        var sawRequest = false
        var latest: CalendarDay?

        for app in apps {
            let requests = try await client.listAnalyticsRequests(appID: app.id)
            let active = requests.filter { !$0.stoppedDueToInactivity }
            guard let request = active.first(where: { $0.accessType == "ONGOING" }) ?? active.first else {
                continue
            }
            sawRequest = true
            let reports = try await client.listAnalyticsReports(requestID: request.id)
            if let discovery = preferredReport(reports, matching: "discovery and engagement") {
                let parsed = try await downloadReport(discovery, appID: app.id, kind: .discovery)
                facts.append(contentsOf: parsed.facts)
                latest = maxDay(latest, parsed.dataThrough)
            }
            if let downloads = preferredReport(reports, matching: "app store downloads") {
                let parsed = try await downloadReport(downloads, appID: app.id, kind: .downloads)
                facts.append(contentsOf: parsed.facts)
                latest = maxDay(latest, parsed.dataThrough)
            }
        }

        let merged = AnalyticsParser.merge(facts)
        let access: AnalyticsAccess
        if !sawRequest {
            access = .missingRequest
        } else if merged.isEmpty {
            access = .awaitingReports
        } else {
            access = .available
        }
        return AnalyticsSnapshot(
            accountID: accountID,
            facts: merged,
            dataThrough: latest ?? merged.map(\.day).max(),
            fetchedAt: clock.now,
            source: .appStoreConnect,
            access: access
        )
    }

    func requestOngoingReports(apps: [StoreApp]) async throws {
        for app in apps {
            let requests = try await client.listAnalyticsRequests(appID: app.id)
            let active = requests.contains { !$0.stoppedDueToInactivity }
            if !active {
                try await client.createOngoingAnalyticsRequest(appID: app.id)
            }
        }
    }

    private enum ReportKind {
        case discovery
        case downloads
    }

    private func preferredReport(_ reports: [AnalyticsReportInfo], matching needle: String) -> AnalyticsReportInfo? {
        let matches = reports.filter { $0.name.lowercased().contains(needle) }
        return matches.first { $0.name.lowercased().contains("standard") } ?? matches.first
    }

    private func downloadReport(
        _ report: AnalyticsReportInfo,
        appID: AppID,
        kind: ReportKind
    ) async throws -> (facts: [AnalyticsFact], dataThrough: CalendarDay?) {
        let instances = try await client.listAnalyticsInstances(reportID: report.id)
            .sorted { $0.processingDate > $1.processingDate }
        var facts: [AnalyticsFact] = []
        var latest: CalendarDay?
        for instance in instances.prefix(35) {
            let urls = try await client.listAnalyticsSegmentURLs(instanceID: instance.id)
            for url in urls {
                let payload = try await segments.download(url)
                let parsed: [AnalyticsFact]
                switch kind {
                case .discovery:
                    parsed = try AnalyticsParser.parseDiscovery(payload, fallbackAppID: appID)
                case .downloads:
                    parsed = try AnalyticsParser.parseDownloads(payload, fallbackAppID: appID)
                }
                facts.append(contentsOf: parsed)
                latest = maxDay(latest, parsed.map(\.day).max())
            }
        }
        return (facts, latest)
    }

    private func maxDay(_ lhs: CalendarDay?, _ rhs: CalendarDay?) -> CalendarDay? {
        switch (lhs, rhs) {
        case let (left?, right?): max(left, right)
        case let (left?, nil): left
        case let (nil, right?): right
        case (nil, nil): nil
        }
    }
}
