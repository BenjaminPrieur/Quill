import Foundation
import QuillCore
import SwiftData

/// Persists what was suggested and what the user did with it.
@MainActor
final class HistoryStore {
    enum Outcome { case accepted, dismissed, ignored }

    let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init() {
        container = Self.open()
    }

    func record(_ suggestion: Suggestion, _ outcome: Outcome, app: String) {
        let error = GrammarError(
            originalText: suggestion.original,
            correctedText: suggestion.replacements.first ?? "",
            explanation: suggestion.title,
            category: suggestion.category,
            sourceApp: app
        )
        error.wasAccepted = outcome == .accepted
        error.wasDismissed = outcome == .dismissed
        context.insert(error)
        save()
    }

    func recordCheck(milliseconds: Int, characters: Int, corrections: Int, app: String, failed: Bool) {
        context.insert(CheckMetric(
            latencyMs: milliseconds, inputCharCount: characters, correctionCount: corrections,
            sourceApp: app, attempts: 1, wasError: failed
        ))
        save()
    }

    private func save() {
        _ = Diagnostics.attempt("History", "Saving") { try context.save() }
    }

    /// Numbers only, for the diagnostics export.
    func checkSummary(since date: Date) -> String {
        let recent = FetchDescriptor<CheckMetric>(predicate: #Predicate { $0.timestamp >= date })
        guard let checks = Diagnostics.attempt("History", "Reading checks", { try context.fetch(recent) }) else { return "unreadable" }
        let latencies = checks.filter { !$0.wasError }.map(\.latencyMs).sorted()
        let median = latencies.isEmpty ? 0 : latencies[latencies.count / 2]
        return "\(checks.count) checks, \(checks.filter(\.wasError).count) failed, median \(median) ms, slowest \(latencies.last ?? 0) ms"
    }

    // MARK: - Opening

    /// Quill's own folder. SwiftData's default location is one file shared by every
    /// unsandboxed app, so it must never be used, let alone deleted.
    static let folder = URL.applicationSupportDirectory.appending(path: "com.bprieur.Quill", directoryHint: .isDirectory)

    private static func open() -> ModelContainer {
        let schema = Schema([GrammarError.self, CheckMetric.self])
        let store = folder.appending(path: "Quill.store")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let container = Diagnostics.attempt("History", "Opening the store", {
            try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: store))
        }) {
            return container
        }
        // Unreadable: keep the old file next to the new one instead of deleting it.
        let stamp = Int(Date.now.timeIntervalSince1970)
        for suffix in ["", "-wal", "-shm"] {
            let file = folder.appending(path: "Quill.store\(suffix)")
            try? FileManager.default.moveItem(at: file, to: folder.appending(path: "Quill-\(stamp).store\(suffix)"))
        }
        Diagnostics.log.write(.error, "History", "The store was set aside and a new one is created")
        if let container = Diagnostics.attempt("History", "Opening the store", {
            try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: store))
        }) {
            return container
        }
        Diagnostics.log.write(.error, "History", "Using a temporary store: history is lost when Quill quits")
        return try! ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }
}
