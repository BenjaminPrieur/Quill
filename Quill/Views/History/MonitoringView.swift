import Charts
import SwiftUI
import SwiftData

struct MonitoringContainerView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var viewModel: MonitoringViewModel?

    var body: some View {
        Group {
            if let viewModel {
                MonitoringView(viewModel: viewModel)
            } else {
                ProgressView()
            }
        }
        .onAppear {
            if viewModel == nil {
                viewModel = MonitoringViewModel(modelContext: modelContext)
            }
        }
    }
}

struct MonitoringView: View {
    @Bindable var viewModel: MonitoringViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                rangePicker
                alertBanner
                summaryCards
                chartsSection
                breakdownSection
            }
            .padding(20)
        }
        .onChange(of: viewModel.selectedRange) { _, _ in
            viewModel.fetch()
        }
    }

    // MARK: - Range Picker

    private var rangePicker: some View {
        HStack {
            Text("Monitoring")
                .font(.title2.weight(.bold))
            Spacer()
            Picker("Range", selection: $viewModel.selectedRange) {
                ForEach(HistoryViewModel.DateRange.allCases) { range in
                    Text(range.rawValue).tag(range)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 300)
        }
    }

    // MARK: - Alert Banner

    @ViewBuilder
    private var alertBanner: some View {
        if let message = viewModel.alertMessage {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                Text(message)
                    .font(.callout.weight(.medium))
                Spacer()
            }
            .padding(12)
            .background(.yellow.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    // MARK: - Summary Cards

    private var summaryCards: some View {
        HStack(spacing: 12) {
            StatCard(
                title: "Avg Latency",
                value: viewModel.formattedLatency(viewModel.averageLatencyMs),
                systemImage: "gauge.with.dots.needle.33percent",
                color: viewModel.isLatencyDegraded ? .red : .green
            )

            StatCard(
                title: "P95 Latency",
                value: viewModel.formattedLatency(viewModel.p95LatencyMs),
                systemImage: "gauge.with.dots.needle.67percent",
                color: viewModel.p95LatencyMs > Constants.latencyP95WarningMs ? .red : .blue
            )

            StatCard(
                title: "Acceptance Rate",
                value: viewModel.errors.isEmpty ? "—" : "\(Int(viewModel.acceptanceRate * 100))%",
                systemImage: "checkmark.circle",
                color: viewModel.isQualityDegraded ? .red : .green
            )

            StatCard(
                title: "Total Checks",
                value: "\(viewModel.totalChecks)",
                systemImage: "text.magnifyingglass",
                color: .blue
            )
        }
    }

    // MARK: - Charts

    private var chartsSection: some View {
        HStack(alignment: .top, spacing: 16) {
            latencyChart
            acceptanceChart
        }
    }

    private var latencyChart: some View {
        VStack(alignment: .leading) {
            Text("Latency Over Time")
                .font(.headline)

            if viewModel.latencyOverTime.isEmpty {
                emptyChart
            } else {
                Chart(viewModel.latencyOverTime, id: \.0) { item in
                    LineMark(
                        x: .value("Date", item.0),
                        y: .value("Latency", item.1)
                    )
                    .foregroundStyle(.blue)
                    .interpolationMethod(.catmullRom)

                    PointMark(
                        x: .value("Date", item.0),
                        y: .value("Latency", item.1)
                    )
                    .foregroundStyle(.blue)
                    .symbolSize(30)

                    AreaMark(
                        x: .value("Date", item.0),
                        y: .value("Latency", item.1)
                    )
                    .foregroundStyle(.blue.opacity(0.1))
                    .interpolationMethod(.catmullRom)

                    RuleMark(y: .value("Warning", Constants.latencyWarningMs))
                        .foregroundStyle(.red.opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 5]))
                        .annotation(position: .top, alignment: .trailing) {
                            Text("Warning")
                                .font(.caption2)
                                .foregroundStyle(.red)
                        }
                }
                .chartYAxisLabel("ms")
                .frame(height: 200)
            }
        }
        .padding()
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var acceptanceChart: some View {
        VStack(alignment: .leading) {
            Text("Acceptance Rate Over Time")
                .font(.headline)

            if viewModel.acceptanceOverTime.isEmpty {
                emptyChart
            } else {
                Chart(viewModel.acceptanceOverTime, id: \.0) { item in
                    LineMark(
                        x: .value("Date", item.0),
                        y: .value("Rate", item.1 * 100)
                    )
                    .foregroundStyle(.green)
                    .interpolationMethod(.catmullRom)

                    PointMark(
                        x: .value("Date", item.0),
                        y: .value("Rate", item.1 * 100)
                    )
                    .foregroundStyle(.green)
                    .symbolSize(30)

                    AreaMark(
                        x: .value("Date", item.0),
                        y: .value("Rate", item.1 * 100)
                    )
                    .foregroundStyle(.green.opacity(0.1))
                    .interpolationMethod(.catmullRom)

                    RuleMark(y: .value("Warning", Constants.acceptanceRateWarning * 100))
                        .foregroundStyle(.red.opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 5]))
                        .annotation(position: .bottom, alignment: .trailing) {
                            Text("Min")
                                .font(.caption2)
                                .foregroundStyle(.red)
                        }
                }
                .chartYAxisLabel("%")
                .chartYScale(domain: 0 ... 100)
                .frame(height: 200)
            }
        }
        .padding()
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Breakdown

    private var breakdownSection: some View {
        HStack(alignment: .top, spacing: 16) {
            outcomePieChart
            appBarChart
        }
    }

    private var outcomePieChart: some View {
        VStack(alignment: .leading) {
            Text("Correction Outcomes")
                .font(.headline)

            if viewModel.errors.isEmpty {
                emptyChart
            } else {
                Chart {
                    SectorMark(
                        angle: .value("Count", viewModel.acceptedCount),
                        innerRadius: .ratio(0.5),
                        angularInset: 1.5
                    )
                    .foregroundStyle(.green)
                    .annotation(position: .overlay) {
                        if viewModel.acceptedCount > 0 {
                            Text("\(viewModel.acceptedCount)")
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                        }
                    }

                    SectorMark(
                        angle: .value("Count", viewModel.dismissedCount),
                        innerRadius: .ratio(0.5),
                        angularInset: 1.5
                    )
                    .foregroundStyle(.red)
                    .annotation(position: .overlay) {
                        if viewModel.dismissedCount > 0 {
                            Text("\(viewModel.dismissedCount)")
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                        }
                    }

                    SectorMark(
                        angle: .value("Count", viewModel.ignoredCount),
                        innerRadius: .ratio(0.5),
                        angularInset: 1.5
                    )
                    .foregroundStyle(.gray)
                    .annotation(position: .overlay) {
                        if viewModel.ignoredCount > 0 {
                            Text("\(viewModel.ignoredCount)")
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                        }
                    }
                }
                .chartForegroundStyleScale([
                    "Accepted": Color.green,
                    "Dismissed": Color.red,
                    "Ignored": Color.gray,
                ])
                .frame(height: 200)

                HStack(spacing: 16) {
                    legendItem(color: .green, label: "Accepted")
                    legendItem(color: .red, label: "Dismissed")
                    legendItem(color: .gray, label: "Ignored")
                }
                .font(.caption)
            }
        }
        .padding()
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var appBarChart: some View {
        VStack(alignment: .leading) {
            Text("Corrections by App")
                .font(.headline)

            let topApps = Array(viewModel.correctionsByApp.prefix(8))
            if topApps.isEmpty {
                emptyChart
            } else {
                Chart(topApps, id: \.0) { item in
                    BarMark(
                        x: .value("Count", item.1),
                        y: .value("App", item.0)
                    )
                    .foregroundStyle(.tint)
                    .annotation(position: .trailing) {
                        Text("\(item.1)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(height: 200)
            }
        }
        .padding()
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Helpers

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label)
        }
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
