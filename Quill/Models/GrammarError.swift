import QuillCore
import Foundation
import SwiftData

@Model
final class GrammarError {
    var id: UUID
    var originalText: String
    var correctedText: String
    var explanation: String
    var categoryRaw: String
    var sourceApp: String
    var timestamp: Date
    var wasAccepted: Bool
    var wasDismissed: Bool

    var category: ErrorCategory {
        get { ErrorCategory(rawValue: categoryRaw) ?? .grammar }
        set { categoryRaw = newValue.rawValue }
    }

    init(
        originalText: String,
        correctedText: String,
        explanation: String,
        category: ErrorCategory,
        sourceApp: String
    ) {
        self.id = UUID()
        self.originalText = originalText
        self.correctedText = correctedText
        self.explanation = explanation
        self.categoryRaw = category.rawValue
        self.sourceApp = sourceApp
        self.timestamp = Date()
        self.wasAccepted = false
        self.wasDismissed = false
    }
}
