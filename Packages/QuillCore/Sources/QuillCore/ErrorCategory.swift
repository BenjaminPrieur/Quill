import Foundation

/// Raw values are persisted in the history store: add cases, never rename them.
public enum ErrorCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case grammar
    case spelling
    case punctuation
    case style
    case wordChoice
    case rephrase

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .grammar: "Grammar"
        case .spelling: "Spelling"
        case .punctuation: "Punctuation"
        case .style: "Style"
        case .wordChoice: "Word Choice"
        case .rephrase: "Clarity"
        }
    }

    public var systemImage: String {
        switch self {
        case .grammar: "textformat"
        case .spelling: "character.magnify"
        case .punctuation: "textformat.abc.dottedunderline"
        case .style: "paintbrush"
        case .wordChoice: "arrow.triangle.swap"
        case .rephrase: "arrow.2.squarepath"
        }
    }

    /// Mistakes, as opposed to optional improvements.
    public var isCorrectness: Bool {
        switch self {
        case .grammar, .spelling, .punctuation: true
        case .style, .wordChoice, .rephrase: false
        }
    }
}
