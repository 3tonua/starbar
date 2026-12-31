import Charts
import StarboardKit
import SwiftUI

struct AnalyticsPanel: View {
    @Bindable var session: AppSession

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            filters
            requestBanner
            summaryCards
            pinButton
            chartOrTable
            footer
        }
        .task { await session.reloadAnalytics() }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker(String(localized: "Period"), selection: periodBinding) {
                Text("7D").tag(AnalyticsPeriod.last7Days)
                Text("30D").tag(AnalyticsPeriod.last30Days)
                Text("90D").tag(AnalyticsPeriod.last90Days)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel(String(localized: "Analytics period"))
            HStack {
                Picker(String(localized: "Metric"), selection: metricBinding) {
                    ForEach(AnalyticsMetric.allCases) { metric in
                        Text(metricTitle(metric)).tag(metric)
                    }
                }
                .labelsHidden()
                Picker(String(localized: "Breakdown"), selection: breakdownBinding) {
                    Text("By Date").tag(AnalyticsBreakdown.date)
                    Text("By Territory").tag(AnalyticsBreakdown.territory)
                    Text("By Source").tag(AnalyticsBreakdown.source)
                }
                .labelsHidden()
            }
            HStack {
                Picker(String(localized: "Territory"), selection: territoryBinding) {
                    Text("All Territories").tag(Optional<String>.none)
                    ForEach(session.analytics?.territories ?? [], id: \.self) { territory in
                        Text(territory).tag(Optional(territory))
                    }
                }
                .labelsHidden()
                Picker(String(localized: "Source"), selection: sourceBinding) {
                    Text("All Sources").tag(Optional<String>.none)
                    ForEach(session.analytics?.sources ?? [], id: \.self) { source in
                        Text(source).tag(Optional(source))
                    }
                }
                .labelsHidden()
            }
        }
    }

    private var summaryCards: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            ForEach(AnalyticsMetric.allCases) { metric in
                Button {
                    Task { await session.setAnalyticsMetric(metric) }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(metricTitle(metric))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        Text(cardValue(metric))
                            .font(.headline.monospacedDigit())
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        session.settings.analyticsMetric == metric ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 8)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(session.settings.analyticsMetric == metric ? .isSelected : [])
            }
        }
    }

    private var pinButton: some View {
        Button(String(localized: "Show selected metric in menu bar")) {
            session.showAnalyticsMetricInMenuBar()
        }
        .controlSize(.small)
        .disabled(session.analyticsOverview[session.settings.analyticsMetric] == nil)
        .accessibilityHint(String(localized: "Puts the selected analytics number next to the menu bar star"))
    }

    @ViewBuilder
    private var chartOrTable: some View {
        if let message = emptyMessage {
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
        } else if session.settings.analyticsBreakdown == .date, let analytics = session.analytics {
            Chart(analytics.points) { point in
                if let value = point.value, let day = point.day {
                    BarMark(
                        x: .value(String(localized: "Day"), day.date(), unit: .day),
                        y: .value(metricTitle(session.settings.analyticsMetric), NSDecimalNumber(decimal: value).doubleValue)
                    )
                }
            }
            .frame(height: 72)
        } else if let analytics = session.analytics {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(analytics.points) { point in
                    HStack {
                        Text(point.key)
                        Spacer()
                        Text(format(point.value, metric: session.settings.analyticsMetric))
                            .monospacedDigit()
                    }
                    .font(.caption)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if session.analytics?.coverage == .partial {
                Text("Some days are missing. Gaps are not shown as zero.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text("Analytics reports omit rows below Apple’s privacy threshold. Missing values are not zero.")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text("Conversion rate is first-time downloads divided by product page views.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var requestBanner: some View {
        if !session.isDemo, session.analyticsAccess == .missingRequest || session.analyticsAccess == .awaitingReports {
            VStack(alignment: .leading, spacing: 8) {
                Text(session.analyticsAccess == .awaitingReports
                     ? String(localized: "The analytics request is already sent.")
                     : String(localized: "Apple creates analytics files only after an Admin requests them once."))
                    .font(.caption)
                if session.analyticsAccess == .missingRequest {
                    Button(String(localized: "Request analytics reports")) {
                        Task { await session.requestAnalyticsReports() }
                    }
                    .disabled(session.isRequestingAnalytics)
                }
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(requestExplanation, id: \.self) { line in
                        Text(line)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if let error = session.analyticsRequestError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private var emptyMessage: String? {
        switch session.analyticsAccess {
        case .disconnected:
            String(localized: "Connect App Store Connect to load analytics.")
        case .permissionDenied:
            String(localized: "This key cannot read analytics reports. Sales and Reports, Finance or Admin access is required.")
        case .missingRequest:
            String(localized: "No analytics files yet. Request reports once to start daily generation.")
        case .awaitingReports:
            String(localized: "Waiting for Apple to publish the first analytics reports.")
        case .offline:
            String(localized: "Analytics could not be refreshed. The last snapshot is shown when available.")
        case .available, .demo:
            session.analytics?.total == nil ? String(localized: "No analytics data for these filters.") : nil
        }
    }

    private var requestExplanation: [String] {
        if session.analyticsAccess == .awaitingReports {
            [
                String(localized: "You do not need to request again for new days."),
                String(localized: "Apple usually publishes the first files in 1–2 days, then adds new daily reports automatically."),
                String(localized: "This is not live website data. A day’s numbers are complete two days after that day."),
                String(localized: "If reports go unused for a long time, Apple may stop generation and Starbar will ask you to request again.")
            ]
        } else {
            [
                String(localized: "You do not need to request again for new days. After this request, Apple publishes daily reports automatically."),
                String(localized: "The first files usually appear in 1–2 days. A day’s numbers are complete two days after that day."),
                String(localized: "This is not live website data."),
                String(localized: "If reports go unused for a long time, Apple may stop generation and Starbar will ask you to request again.")
            ]
        }
    }

    private func cardValue(_ metric: AnalyticsMetric) -> String {
        format(session.analyticsOverview[metric], metric: metric)
    }

    private func format(_ value: Decimal?, metric: AnalyticsMetric) -> String {
        guard let value else { return String(localized: "No data") }
        if metric == .conversionRate {
            return Formatters.percent(value).replacingOccurrences(of: "+", with: "")
        }
        return NSDecimalNumber(decimal: value).intValue.formatted()
    }

    private func metricTitle(_ metric: AnalyticsMetric) -> String {
        switch metric {
        case .impressions: String(localized: "Impressions")
        case .productPageViews: String(localized: "Product Page Views")
        case .conversionRate: String(localized: "Conversion Rate")
        case .firstTimeDownloads: String(localized: "First-Time Downloads")
        case .redownloads: String(localized: "Redownloads")
        case .updates: String(localized: "Updates")
        case .taps: String(localized: "Taps")
        }
    }

    private var periodBinding: Binding<AnalyticsPeriod> {
        Binding(
            get: { session.settings.analyticsPeriod },
            set: { period in Task { await session.setAnalyticsPeriod(period) } }
        )
    }

    private var metricBinding: Binding<AnalyticsMetric> {
        Binding(
            get: { session.settings.analyticsMetric },
            set: { metric in Task { await session.setAnalyticsMetric(metric) } }
        )
    }

    private var breakdownBinding: Binding<AnalyticsBreakdown> {
        Binding(
            get: { session.settings.analyticsBreakdown },
            set: { breakdown in Task { await session.setAnalyticsBreakdown(breakdown) } }
        )
    }

    private var territoryBinding: Binding<String?> {
        Binding(
            get: { session.settings.analyticsTerritory },
            set: { territory in Task { await session.setAnalyticsTerritory(territory) } }
        )
    }

    private var sourceBinding: Binding<String?> {
        Binding(
            get: { session.settings.analyticsSource },
            set: { source in Task { await session.setAnalyticsSource(source) } }
        )
    }
}
