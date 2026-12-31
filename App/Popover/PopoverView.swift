import AppKit
import Charts
import StarboardKit
import SwiftUI

struct PopoverView: View {
    @Bindable var session: AppSession
    var openSettings: () -> Void
    var quit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            statusBanner
            controls
            tabPicker
            tabContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 400, height: 640)
        .background(.background)
    }

    private var tabPicker: some View {
        Picker(String(localized: "Popover section"), selection: tabBinding) {
            Text("Analytics").tag(PopoverTab.analytics)
            Text("Reviews").tag(PopoverTab.reviews)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityLabel(String(localized: "Popover section"))
    }

    @ViewBuilder
    private var tabContent: some View {
        switch session.settings.popoverTab {
        case .analytics:
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    AnalyticsPanel(session: session)
                    Divider()
                    salesPeriod
                    metrics
                    chart
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .defaultScrollAnchor(.top)
        case .reviews:
            VStack(alignment: .leading, spacing: 12) {
                reviewHeader
                reviewList
                Spacer(minLength: 0)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Starbar")
                .font(.headline)
            if session.isDemo {
                Text("Demo")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
                    .accessibilityLabel(String(localized: "Demo mode"))
            }
            Spacer()
            Text(headerPeriodLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var statusBanner: some View {
        if let message = statusMessage {
            Text(message)
                .font(.caption)
                .foregroundStyle(.primary)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel(message)
        }
    }

    private var controls: some View {
        Picker(String(localized: "App"), selection: appBinding) {
            Text("All Apps").tag(Optional<String>.none)
            ForEach(session.apps) { app in
                Text(app.name).tag(Optional(app.id.rawValue))
            }
        }
        .labelsHidden()
        .accessibilityLabel(String(localized: "App selection"))
    }

    private var salesPeriod: some View {
        HStack {
            Text("Sales")
                .font(.subheadline.weight(.semibold))
            Spacer()
            Picker(String(localized: "Period"), selection: periodBinding) {
                Text("7D").tag(MetricPeriod.last7Days)
                Text("30D").tag(MetricPeriod.last30Days)
            }
            .pickerStyle(.segmented)
            .frame(width: 92)
            .accessibilityLabel(String(localized: "Sales period"))
        }
    }

    private var metrics: some View {
        HStack(spacing: 8) {
            metricCard(
                title: String(localized: "First-time downloads"),
                value: downloadsValue,
                comparison: session.summary?.downloads.comparison,
                coverage: session.summary?.downloads.coverage,
                selected: session.settings.selectedMetric == .firstTimeDownloads
            ) {
                Task { await session.setMetric(.firstTimeDownloads) }
            }
            metricCard(
                title: String(localized: "Estimated proceeds"),
                value: proceedsValue,
                comparison: proceedsComparison,
                coverage: session.summary?.proceeds.coverage,
                selected: session.settings.selectedMetric == .estimatedProceeds,
                valueFont: proceedsLines.count > 1 ? .headline : .title3
            ) {
                Task { await session.setMetric(.estimatedProceeds) }
            }
        }
    }

    private var chart: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(chartTitle)
                .font(.caption)
                .foregroundStyle(.secondary)
            if let series = session.series, series.points.contains(where: { $0.value != nil }) {
                Chart(series.points) { point in
                    if let value = point.value {
                        BarMark(
                            x: .value(String(localized: "Day"), point.day.date(), unit: .day),
                            y: .value(chartTitle, NSDecimalNumber(decimal: value).doubleValue)
                        )
                        .foregroundStyle(Color.accentColor)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: session.settings.selectedPeriod == .last7Days ? 1 : 5)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    }
                }
                .frame(height: 72)
                .accessibilityLabel(chartTitle)
                if series.coverage.status == .partial {
                    Text("Some days are missing. Gaps are not shown as zero.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(emptyChartMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
            }
        }
    }

    private var reviewHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Reviews")
                .font(.subheadline.weight(.semibold))
            Picker(String(localized: "Review filter"), selection: filterBinding) {
                Text("All").tag(ReviewFilter.all)
                Text("Unread").tag(ReviewFilter.unread)
                Text("Unanswered").tag(ReviewFilter.unanswered)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel(String(localized: "Review filter"))
        }
    }

    private var reviewList: some View {
        Group {
            if session.reviews.isEmpty {
                Text(emptyReviewsMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(session.reviews) { review in
                            ReviewRow(
                                review: review,
                                appName: session.appName(for: review.appID),
                                isUnread: session.unreadKeys.contains(review.key),
                                isExpanded: session.expandedReviewID == review.id
                            ) {
                                Task { await session.toggleExpanded(review) }
                            }
                        }
                    }
                }
                .defaultScrollAnchor(.top)
                .frame(maxHeight: .infinity)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(dataThroughLabel)
                    Text(syncLabel)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Refresh")) {
                    Task { await session.refresh() }
                }
                .disabled(session.isRefreshing)
                .keyboardShortcut("r", modifiers: [.command])
                .accessibilityLabel(String(localized: "Refresh"))
            }
            if !session.isDemo, let version = Updater.shared.availableVersion {
                HStack {
                    Text("Starbar \(version) is available.")
                        .font(.caption)
                    Spacer()
                    Button(String(localized: "Update")) { Updater.shared.update() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
            }
            HStack {
                Button(String(localized: "App Store Connect")) {
                    NSWorkspace.shared.open(URL(string: "https://appstoreconnect.apple.com/")!)
                }
                .accessibilityHint(String(localized: "Opens App Store Connect in the browser"))
                Spacer()
                Button(String(localized: "Settings")) { openSettings() }
                    .keyboardShortcut(",", modifiers: [.command])
                Button(String(localized: "Quit")) { quit() }
                    .keyboardShortcut("q", modifiers: [.command])
            }
            .controlSize(.small)
        }
    }

    private func metricCard(
        title: String,
        value: String,
        comparison: PeriodComparison?,
        coverage: Coverage?,
        selected: Bool,
        valueFont: Font = .title3,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(valueFont.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)
                Text(comparisonText(comparison, coverage: coverage))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(selected ? Color.accentColor : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(value), \(comparisonText(comparison, coverage: coverage))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var appBinding: Binding<String?> {
        Binding(
            get: { session.settings.selectedAppID },
            set: { newValue in
                Task {
                    if let newValue {
                        await session.setSelection(.app(AppID(newValue)))
                    } else {
                        await session.setSelection(.all)
                    }
                }
            }
        )
    }

    private var tabBinding: Binding<PopoverTab> {
        Binding(
            get: { session.settings.popoverTab },
            set: { session.setPopoverTab($0) }
        )
    }

    private var periodBinding: Binding<MetricPeriod> {
        Binding(
            get: { session.settings.selectedPeriod },
            set: { period in Task { await session.setPeriod(period) } }
        )
    }

    private var filterBinding: Binding<ReviewFilter> {
        Binding(
            get: { session.settings.reviewFilter },
            set: { filter in Task { await session.setFilter(filter) } }
        )
    }

    private var headerPeriodLabel: String {
        if session.settings.popoverTab == .analytics, let analytics = session.analytics {
            return "\(Formatters.day(analytics.range.start)) – \(Formatters.day(analytics.range.end))"
        }
        guard let summary = session.summary else { return "" }
        return "\(Formatters.day(summary.range.start)) – \(Formatters.day(summary.range.end))"
    }

    private var downloadsValue: String {
        if session.salesAccess == .permissionDenied { return String(localized: "No access") }
        if session.salesAccess == .disconnected { return String(localized: "Not connected") }
        if session.salesAccess == .missingVendor { return String(localized: "Needs vendor number") }
        guard let value = session.summary?.downloads.downloads else { return String(localized: "No data") }
        return Formatters.downloads(value)
    }

    private var proceedsValue: String {
        if session.salesAccess == .permissionDenied { return String(localized: "No access") }
        if session.salesAccess == .disconnected { return String(localized: "Not connected") }
        if session.salesAccess == .missingVendor { return String(localized: "Needs vendor number") }
        guard let proceeds = session.summary?.proceeds.proceedsByCurrency, !proceeds.isEmpty else {
            return String(localized: "No data")
        }
        return proceedsLines.joined(separator: "\n")
    }

    private var proceedsLines: [String] {
        guard let proceeds = session.summary?.proceeds.proceedsByCurrency, !proceeds.isEmpty else {
            return []
        }
        return proceeds.keys.sorted().map { currency in
            Formatters.money(proceeds[currency] ?? 0, currency: currency)
        }
    }

    private var proceedsComparison: PeriodComparison? {
        guard let proceeds = session.summary?.proceeds.proceedsByCurrency, proceeds.count == 1 else { return nil }
        return session.summary?.proceeds.comparison
    }

    private var chartTitle: String {
        switch session.settings.selectedMetric {
        case .firstTimeDownloads:
            String(localized: "Daily first-time downloads")
        case .estimatedProceeds:
            if let currency = session.series?.currency {
                String(localized: "Daily estimated proceeds (\(currency.rawValue))")
            } else {
                String(localized: "Daily estimated proceeds")
            }
        }
    }

    private var emptyChartMessage: String {
        if session.salesAccess == .permissionDenied {
            return String(localized: "Sales reports are unavailable with the current access.")
        }
        if session.salesAccess == .disconnected {
            return String(localized: "Connect App Store Connect to load downloads and proceeds.")
        }
        if session.salesAccess == .missingVendor {
            return String(localized: "Add a Vendor Number in Settings to load downloads and proceeds.")
        }
        return String(localized: "No sales data for this period.")
    }

    private var emptyReviewsMessage: String {
        if session.reviewsAccess == .disconnected {
            return String(localized: "Connect App Store Connect or try Demo to see reviews.")
        }
        switch session.settings.reviewFilter {
        case .unread: return String(localized: "No unread reviews.")
        case .unanswered: return String(localized: "No unanswered reviews.")
        case .all: return String(localized: "No reviews yet.")
        }
    }

    private var dataThroughLabel: String {
        if let day = session.freshness.dataThrough {
            return String(localized: "Data through \(Formatters.day(day))")
        }
        return String(localized: "No report date")
    }

    private var syncLabel: String {
        if let date = session.freshness.fetchedAt {
            return String(localized: "Last sync \(Formatters.dateTime(date))")
        }
        return String(localized: "Not synced yet")
    }

    private var statusMessage: String? {
        if session.isDemo, session.settings.demoScenario == .delayed {
            return String(localized: "Demo: sales reports are delayed. The data-through date is earlier than yesterday.")
        }
        if session.lastError == .offline || session.settings.demoScenario == .offline && session.isDemo {
            return String(localized: "No network. Showing the last successful snapshot.")
        }
        if session.lastError == .disconnected {
            return String(localized: "No App Store Connect access. Try Demo or connect an account in Settings.")
        }
        if session.lastError == .unauthorized || session.lastError == .tokenExpired {
            return String(localized: "The API key was rejected. Check the Key ID, Issuer ID and .p8 file.")
        }
        if case .rateLimited = session.lastError {
            return String(localized: "App Store Connect asked Starbar to wait before refreshing again.")
        }
        if session.freshness.isStale, session.lastError != nil {
            return String(localized: "Showing the last successful snapshot. Refresh to try again.")
        }
        if session.salesAccess == .permissionDenied {
            return String(localized: "Reviews are available. Sales reports need additional access.")
        }
        if session.salesAccess == .missingVendor, session.isConnected {
            return String(localized: "Reviews can load. Sales reports need a Vendor Number.")
        }
        if session.settings.demoScenario == .empty && session.isDemo {
            return String(localized: "Demo: this account currently has no reviews or sales data.")
        }
        return nil
    }

    private func comparisonText(_ comparison: PeriodComparison?, coverage: Coverage?) -> String {
        if coverage?.status == .missing { return String(localized: "Missing data") }
        guard let comparison else { return String(localized: "Compared separately by currency") }
        if coverage?.status == .partial || !comparison.comparable {
            return String(localized: "Partial period")
        }
        if comparison.baselineIsZero {
            return String(localized: "No previous baseline")
        }
        if let relative = comparison.relativeChange {
            return String(localized: "\(Formatters.percent(relative)) vs previous period")
        }
        return String(localized: "vs previous period")
    }
}

private struct ReviewRow: View {
    let review: Review
    let appName: String
    let isUnread: Bool
    let isExpanded: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(stars)
                        .font(.caption)
                        .accessibilityLabel(review.rating == 1 ? String(localized: "1 star") : String(localized: "\(review.rating) stars"))
                    Text(appName)
                        .font(.caption.weight(.semibold))
                    Spacer()
                    if isUnread {
                        Text("Unread")
                            .font(.caption2.weight(.semibold))
                    }
                    Text(review.hasResponse ? String(localized: "Replied") : String(localized: "No reply"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(review.title)
                    .font(.callout.weight(isUnread ? .semibold : .regular))
                    .lineLimit(isExpanded ? nil : 1)
                if isExpanded {
                    Text(review.body)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text(review.territory)
                    Text(Formatters.reviewDate(review.createdAt))
                    Text(review.reviewerNickname)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(isUnread ? 0.12 : 0.06), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint(String(localized: "Expands the review and marks it as read"))
    }

    private var stars: String {
        String(repeating: "★", count: review.rating) + String(repeating: "☆", count: max(0, 5 - review.rating))
    }

    private var accessibilityText: String {
        var parts = [
            appName,
            review.rating == 1 ? String(localized: "1 star") : String(localized: "\(review.rating) stars"),
            review.title,
            review.territory,
            Formatters.reviewDate(review.createdAt),
            review.hasResponse ? String(localized: "Replied") : String(localized: "No reply"),
        ]
        if isUnread { parts.append(String(localized: "Unread")) }
        if isExpanded { parts.append(review.body) }
        return parts.joined(separator: ", ")
    }
}
