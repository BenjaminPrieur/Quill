import QuillCore
import SwiftUI
import Charts

struct StatsView: View {
    let viewModel: HistoryViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                summaryCards
                chartsSection
            }
            .padding(20)
        }
    }

    // MARK: - Summary Cards

    private var summaryCards: some View {
        HStack(spacing: 12) {
            StatCard(
                title: "Total Errors",
                value: "\(viewModel.totalErrors)",
                systemImage: "exclamationmark.circle",
                color: .red
            )

            StatCard(
                title: "Most Common",
                value: viewModel.mostCommonCategory?.displayName ?? "—",
                systemImage: viewModel.mostCommonCategory?.systemImage ?? "questionmark",
                color: viewModel.mostCommonCategory?.swiftUIColor ?? .gray
            )

            StatCard(
                title: "Weekly Trend",
                value: trendText,
                systemImage: trendIcon,
                color: trendColor
            )
        }
    }

    private var trendText: String {
        guard let trend = viewModel.improvementTrend else { return "—" }
        let sign = trend > 0 ? "+" : ""
        return "\(sign)\(Int(trend))%"
    }

    private var trendIcon: String {
        guard let trend = viewModel.improvementTrend else { return "minus" }
        return trend <= 0 ? "arrow.down.right" : "arrow.up.right"
    }

    private var trendColor: Color {
        guard let trend = viewModel.improvementTrend else { return .gray }
        return trend <= 0 ? .green : .orange
    }

    // MARK: - Charts

    private var chartsSection: some View {
        HStack(alignment: .top, spacing: 16) {
            categoryPieChart
            timelineChart
        }
    }

    private var categoryPieChart: some View {
        VStack(alignment: .leading) {
            Text("Errors by Category")
                .font(.headline)

            if viewModel.errorsByCategory.isEmpty {
                emptyChart
            } else {
                Chart(ErrorCategory.allCases) { category in
                    let count = viewModel.errorsByCategory[category] ?? 0
                    SectorMark(
                        angle: .value("Count", count),
                        innerRadius: .ratio(0.5),
                        angularInset: 1.5
                    )
                    .foregroundStyle(category.swiftUIColor)
                    .annotation(position: .overlay) {
                        if count > 0 {
                            Text("\(count)")
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                        }
                    }
                }
                .chartLegend(position: .bottom, spacing: 8)
                .frame(height: 200)
            }
        }
        .padding()
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var timelineChart: some View {
        VStack(alignment: .leading) {
            Text("Errors Over Time")
                .font(.headline)

            if viewModel.errorsOverTime.isEmpty {
                emptyChart
            } else {
                Chart(viewModel.errorsOverTime, id: \.0) { item in
                    LineMark(
                        x: .value("Date", item.0),
                        y: .value("Errors", item.1)
                    )
                    .foregroundStyle(.tint)
                    .interpolationMethod(.catmullRom)

                    PointMark(
                        x: .value("Date", item.0),
                        y: .value("Errors", item.1)
                    )
                    .foregroundStyle(.tint)
                    .symbolSize(30)

                    AreaMark(
                        x: .value("Date", item.0),
                        y: .value("Errors", item.1)
                    )
                    .foregroundStyle(.tint.opacity(0.1))
                    .interpolationMethod(.catmullRom)
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                    }
                }
                .frame(height: 200)
            }
        }
        .padding()
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var emptyChart: some View {
        VStack {
            Image(systemName: "chart.bar.xaxis")
                .font(.title)
                .foregroundStyle(.tertiary)
            Text("No data yet")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(height: 200)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Stat Card

struct StatCard: View {
    let title: String
    let value: String
    let systemImage: String
    let color: Color

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(color)

            Text(value)
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)

            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
