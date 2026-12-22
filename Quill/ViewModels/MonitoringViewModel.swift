import Foundation
import SwiftData

@MainActor
@Observable
final class MonitoringViewModel {
    private let modelContext: ModelContext

    var metrics: [CheckMetric] = []
    var errors: [GrammarError] = []
    var selectedRange: HistoryViewModel.DateRange = .week

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
        fetch()
    }

    func fetch() {
        // Fetch CheckMetrics
        var metricDescriptor = FetchDescriptor<CheckMetric>(
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        if let startDate = selectedRange.startDate {
            metricDescriptor.predicate = #Predicate<CheckMetric> {
                $0.timestamp >= startDate
            }
        }
        metrics = Diagnostics.attempt("History", "Reading checks") { try modelContext.fetch(metricDescriptor) } ?? []

        // Fetch GrammarErrors for acceptance tracking
        var errorDescriptor = FetchDescriptor<GrammarError>(
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        if let startDate = selectedRange.startDate {
            errorDescriptor.predicate = #Predicate<GrammarError> {
                $0.timestamp >= startDate
            }
        }
        errors = Diagnostics.attempt("History", "Reading history") { try modelContext.fetch(errorDescriptor) } ?? []
    }

    // MARK: - Latency Stats

    var averageLatencyMs: Int {
        let successful = metrics.filter { !$0.wasError }
        guard !successful.isEmpty else { return 0 }
        return successful.map(\.latencyMs).reduce(0, +) / successful.count
    }

    var p95LatencyMs: Int {
        let sorted = metrics.filter { !$0.wasError }.map(\.latencyMs).sorted()
        guard !sorted.isEmpty else { return 0 }
        let index = Int(Double(sorted.count) * 0.95)
        return sorted[min(index, sorted.count - 1)]
    }

    var latencyOverTime: [(Date, Int)] {
        let calendar = Calendar.current
        let successful = metrics.filter { !$0.wasError }
        let grouped = Dictionary(grouping: successful) { metric in
            calendar.startOfDay(for: metric.timestamp)
        }
        return grouped
            .map { day, dayMetrics in
                let avg = dayMetrics.map(\.latencyMs).reduce(0, +) / dayMetrics.count
                return (day, avg)
            }
            .sorted { $0.0 < $1.0 }
    }

    // MARK: - Quality Stats

    var totalChecks: Int { metrics.count }

    var totalCorrections: Int { errors.count }

    var acceptedCount: Int { errors.filter(\.wasAccepted).count }

    var dismissedCount: Int { errors.filter(\.wasDismissed).count }

    var ignoredCount: Int { errors.filter { !$0.wasAccepted && !$0.wasDismissed }.count }

    var acceptanceRate: Double {
        guard !errors.isEmpty else { return 0 }
        return Double(acceptedCount) / Double(errors.count)
    }

    var dismissRate: Double {
        guard !errors.isEmpty else { return 0 }
        return Double(dismissedCount) / Double(errors.count)
    }

    var acceptanceOverTime: [(Date, Double)] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: errors) { error in
            calendar.startOfDay(for: error.timestamp)
        }
        return grouped
            .map { day, dayErrors in
                let accepted = dayErrors.filter(\.wasAccepted).count
                let rate = dayErrors.isEmpty ? 0 : Double(accepted) / Double(dayErrors.count)
                return (day, rate)
            }
            .sorted { $0.0 < $1.0 }
    }

    var errorRate: Double {
        guard !metrics.isEmpty else { return 0 }
        return Double(metrics.filter(\.wasError).count) / Double(metrics.count)
    }

    var correctionsByApp: [(String, Int)] {
        let grouped = Dictionary(grouping: errors, by: \.sourceApp)
        return grouped
            .map { ($0.key, $0.value.count) }
            .sorted { $0.1 > $1.1 }
    }

    // MARK: - Alert States

    var isLatencyDegraded: Bool {
        averageLatencyMs > Constants.latencyWarningMs && metrics.count >= Constants.minimumSamplesForAlert
    }

    var isQualityDegraded: Bool {
        acceptanceRate < Constants.acceptanceRateWarning && errors.count >= Constants.minimumSamplesForAlert
    }

    var alertMessage: String? {
        var messages: [String] = []
        if isLatencyDegraded {
            messages.append("Avg latency: \(formattedLatency(averageLatencyMs))")
        }
        if isQualityDegraded {
            messages.append("Acceptance rate: \(Int(acceptanceRate * 100))%")
        }
        return messages.isEmpty ? nil : messages.joined(separator: " · ")
    }

    func formattedLatency(_ ms: Int) -> String {
        if ms >= 1000 {
            return String(format: "%.1fs", Double(ms) / 1000.0)
        }
        return "\(ms)ms"
    }
}
