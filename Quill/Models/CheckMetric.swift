import Foundation
import SwiftData

@Model
final class CheckMetric {
    var id: UUID
    var timestamp: Date
    var latencyMs: Int
    var inputCharCount: Int
    var correctionCount: Int
    var sourceApp: String
    var attempts: Int
    var wasError: Bool

    init(
        latencyMs: Int,
        inputCharCount: Int,
        correctionCount: Int,
        sourceApp: String,
        attempts: Int,
        wasError: Bool
    ) {
        self.id = UUID()
        self.timestamp = Date()
        self.latencyMs = latencyMs
        self.inputCharCount = inputCharCount
        self.correctionCount = correctionCount
        self.sourceApp = sourceApp
        self.attempts = attempts
        self.wasError = wasError
    }
}
