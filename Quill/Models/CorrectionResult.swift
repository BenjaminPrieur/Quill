import Foundation

struct CorrectionResult: Codable, Identifiable {
    var id: UUID = UUID()
    let original: String
    let corrected: String
    let explanation: String
    let category: ErrorCategory

    enum CodingKeys: String, CodingKey {
        case original, corrected, explanation, category
    }

    init(original: String, corrected: String, explanation: String, category: ErrorCategory) {
        self.original = original
        self.corrected = corrected
        self.explanation = explanation
        self.category = category
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = UUID()
        self.original = try container.decode(String.self, forKey: .original)
        self.corrected = try container.decode(String.self, forKey: .corrected)
        self.explanation = try container.decode(String.self, forKey: .explanation)

        let categoryString = try container.decode(String.self, forKey: .category)
        self.category = ErrorCategory(rawValue: categoryString) ?? .grammar
    }
}

struct OllamaCorrectionResponse: Codable {
    let corrections: [CorrectionResult]
}
