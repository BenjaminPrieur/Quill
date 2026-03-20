import Foundation

enum ErrorCategory: String, Codable, CaseIterable, Identifiable {
    case grammar
    case spelling
    case style
    case wordChoice
    case rephrase

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .grammar: "Grammar"
        case .spelling: "Spelling"
        case .style: "Style"
        case .wordChoice: "Word Choice"
        case .rephrase: "Rephrase"
        }
    }

    var color: String {
        switch self {
        case .grammar: "red"
        case .spelling: "orange"
        case .style: "blue"
        case .wordChoice: "purple"
        case .rephrase: "green"
        }
    }

    var systemImage: String {
        switch self {
        case .grammar: "textformat"
        case .spelling: "character.magnify"
        case .style: "paintbrush"
        case .wordChoice: "arrow.triangle.swap"
        case .rephrase: "arrow.2.squarepath"
        }
    }
}
