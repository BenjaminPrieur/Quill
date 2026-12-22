import QuillCore
import Foundation
import SwiftData

@MainActor
@Observable
final class HistoryViewModel {
    private let modelContext: ModelContext

    var errors: [GrammarError] = []
    var selectedCategory: ErrorCategory?
    var selectedRange: DateRange = .all
    var searchText = ""

    enum DateRange: String, CaseIterable, Identifiable {
        case day = "Today"
        case week = "This Week"
        case month = "This Month"
        case all = "All Time"

        var id: String { rawValue }

        var startDate: Date? {
            let calendar = Calendar.current
            switch self {
            case .day: return calendar.startOfDay(for: Date())
            case .week: return calendar.date(byAdding: .day, value: -7, to: Date())
            case .month: return calendar.date(byAdding: .month, value: -1, to: Date())
            case .all: return nil
            }
        }
    }

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
        fetchErrors()
    }

    func fetchErrors() {
        var descriptor = FetchDescriptor<GrammarError>(
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )

        // Build predicate
        if let category = selectedCategory, let startDate = selectedRange.startDate {
            let categoryRaw = category.rawValue
            descriptor.predicate = #Predicate<GrammarError> {
                $0.categoryRaw == categoryRaw && $0.timestamp >= startDate
            }
        } else if let category = selectedCategory {
            let categoryRaw = category.rawValue
            descriptor.predicate = #Predicate<GrammarError> {
                $0.categoryRaw == categoryRaw
            }
        } else if let startDate = selectedRange.startDate {
            descriptor.predicate = #Predicate<GrammarError> {
                $0.timestamp >= startDate
            }
        }

        errors = Diagnostics.attempt("History", "Reading history") { try modelContext.fetch(descriptor) } ?? []

        // Apply search filter in memory
        if !searchText.isEmpty {
            let query = searchText.lowercased()
            errors = errors.filter {
                $0.originalText.lowercased().contains(query) ||
                $0.correctedText.lowercased().contains(query) ||
                $0.explanation.lowercased().contains(query)
            }
        }
    }

    // MARK: - Computed Stats

    var errorsByCategory: [ErrorCategory: Int] {
        Dictionary(grouping: errors, by: \.category)
            .mapValues(\.count)
    }

    var errorsOverTime: [(Date, Int)] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: errors) { error in
            calendar.startOfDay(for: error.timestamp)
        }
        return grouped
            .map { ($0.key, $0.value.count) }
            .sorted { $0.0 < $1.0 }
    }

    var totalErrors: Int { errors.count }

    var mostCommonCategory: ErrorCategory? {
        errorsByCategory.max(by: { $0.value < $1.value })?.key
    }

    var improvementTrend: Double? {
        let calendar = Calendar.current
        let now = Date()
        guard let oneWeekAgo = calendar.date(byAdding: .day, value: -7, to: now),
              let twoWeeksAgo = calendar.date(byAdding: .day, value: -14, to: now) else {
            return nil
        }

        let thisWeek = errors.filter { $0.timestamp >= oneWeekAgo }.count
        let lastWeek = errors.filter { $0.timestamp >= twoWeeksAgo && $0.timestamp < oneWeekAgo }.count

        guard lastWeek > 0 else { return nil }
        return Double(thisWeek - lastWeek) / Double(lastWeek) * 100
    }

    func deleteError(_ error: GrammarError) {
        modelContext.delete(error)
        _ = Diagnostics.attempt("History", "Deleting an entry") { try modelContext.save() }
        fetchErrors()
    }
}
