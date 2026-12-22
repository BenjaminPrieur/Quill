import Foundation
import NaturalLanguage

public struct Sentence: Equatable, Sendable {
    public let range: NSRange
    public let text: String
}

public enum SentenceSplitter {
    /// Sentences in order, trimmed of surrounding whitespace. A line break always ends a sentence.
    public static func split(_ text: String) -> [Sentence] {
        guard !text.isEmpty else { return [] }
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var sentences: [Sentence] = []

        text.enumerateSubstrings(in: text.startIndex..., options: [.byParagraphs, .substringNotRequired]) { _, line, _, _ in
            guard !line.isEmpty else { return }
            for token in tokenizer.tokens(for: line) {
                let clamped = token.clamped(to: line)
                if let sentence = trimmed(clamped, in: text) { sentences.append(sentence) }
            }
        }
        return sentences
    }

    private static func trimmed(_ range: Range<String.Index>, in text: String) -> Sentence? {
        var lower = range.lowerBound
        var upper = range.upperBound
        while lower < upper, text[lower].isWhitespace { lower = text.index(after: lower) }
        while lower < upper, text[text.index(before: upper)].isWhitespace { upper = text.index(before: upper) }
        guard lower < upper else { return nil }
        return Sentence(range: NSRange(lower..<upper, in: text), text: String(text[lower..<upper]))
    }
}
