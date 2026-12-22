import Foundation

public struct CheckOptions: Equatable, Sendable {
    /// Flag missing commas and end punctuation, which are often a matter of taste in chat.
    public var flagsPunctuation: Bool
    public var dictionary: Set<String>

    public init(flagsPunctuation: Bool = false, dictionary: Set<String> = []) {
        self.flagsPunctuation = flagsPunctuation
        self.dictionary = Set(dictionary.map { $0.lowercased() })
    }
}

/// Turns raw engine output into suggestions worth showing. Ranges are relative to the sentence.
public enum SuggestionBuilder {
    /// Below this, the model rewrote or answered the text instead of proofreading it.
    static let minimumSimilarity = 0.5

    /// - Returns: nil when the answer is not a proofread version of the sentence.
    public static func fromModel(
        sentence: String,
        corrected: String,
        options: CheckOptions,
        isMisspelled: (String) -> Bool
    ) -> [Suggestion]? {
        let corrected = matchingTypography(corrected.trimmingCharacters(in: .whitespacesAndNewlines), to: sentence)
        let wordCount = TextDiff.tokenize(sentence).filter(\.isWord).count
        // Too few words to compare word by word: compare letters.
        let similarity = wordCount <= 4
            ? TextDiff.letterSimilarity(sentence, corrected)
            : TextDiff.similarity(sentence, corrected)
        guard !corrected.isEmpty, similarity >= minimumSimilarity else { return nil }

        let protected = ProtectedText.ranges(in: sentence)
        return TextDiff.edits(from: sentence, to: corrected).compactMap { edit in
            guard let edit = options.flagsPunctuation ? edit : keepingPunctuation(edit) else { return nil }
            guard !protected.contains(where: { NSIntersectionRange($0, edit.range).length > 0 }),
                  !options.dictionary.contains(edit.original.lowercased()),
                  let kind = classify(edit, in: sentence, options: options, isMisspelled: isMisspelled)
            else { return nil }
            return Suggestion(
                range: edit.range,
                original: edit.original,
                replacements: [edit.replacement],
                category: kind.category,
                title: kind.title,
                source: .model
            )
        }
    }

    /// Model edits win. A speller hit the model saw and left alone is kept only when the
    /// speller is confident, which removes most false positives on names and jargon.
    public static func merge(
        speller: [Suggestion], model: [Suggestion]?, confident: Set<String>
    ) -> [Suggestion] {
        guard let model else { return speller }
        var result = model.map { edit -> Suggestion in
            guard let match = speller.first(where: { $0.range == edit.range }) else { return edit }
            let extras = match.replacements.filter { !edit.replacements.contains($0) }
            return Suggestion(
                range: edit.range, original: edit.original,
                replacements: Array((edit.replacements + extras).prefix(3)),
                category: match.category, title: match.title, source: .model
            )
        }
        for hit in speller where confident.contains(hit.original) {
            if !model.contains(where: { NSIntersectionRange($0.range, hit.range).length > 0 }) {
                result.append(hit)
            }
        }
        return result.sorted { $0.range.location < $1.range.location }
    }

    /// Accepts a tightened sentence only when it is clearly shorter and keeps every fact.
    public static func clarity(sentence: String, rewritten: String) -> Suggestion? {
        let rewritten = matchingTypography(rewritten.trimmingCharacters(in: .whitespacesAndNewlines), to: sentence)
        let before = TextDiff.tokenize(sentence).filter(\.isWord).map(\.text)
        let after = TextDiff.tokenize(rewritten).filter(\.isWord).map(\.text)
        guard after.count >= 3, Double(after.count) <= Double(before.count) * 0.8 else { return nil }
        let kept = Set(after.map { $0.lowercased() })
        let facts = before.dropFirst().filter { $0.first!.isUppercase && $0 != "I" || $0.contains(where: \.isNumber) }
        guard facts.allSatisfy({ kept.contains($0.lowercased()) }) else { return nil }
        guard negations(before) == negations(after) else { return nil }
        let novel = kept.subtracting(before.map { $0.lowercased() }).count
        guard Double(novel) <= Double(after.count) * 0.5 else { return nil }
        guard ProtectedText.ranges(in: sentence).allSatisfy({
            rewritten.contains((sentence as NSString).substring(with: $0))
        }) else { return nil }
        return Suggestion(
            range: NSRange(location: 0, length: sentence.utf16.count),
            original: sentence, replacements: [rewritten],
            category: .rephrase, title: "Make this sentence clearer", source: .model
        )
    }

    // MARK: - Private

    private static func negations(_ words: [String]) -> Bool {
        let markers: Set<String> = ["not", "no", "never", "none", "cannot", "without", "ne", "pas", "jamais", "sans", "aucun"]
        return words.contains {
            let word = $0.lowercased().replacingOccurrences(of: "’", with: "'")
            return markers.contains(word) || word.hasSuffix("n't")
        }
    }

    /// The model may swap curly quotes or non-breaking spaces; that is not a correction.
    private static func matchingTypography(_ corrected: String, to source: String) -> String {
        var result = corrected
        if source.contains("’"), !source.contains("'") {
            result = result.replacingOccurrences(of: "'", with: "’")
        } else if !source.contains("’") {
            result = result.replacingOccurrences(of: "’", with: "'")
        }
        if !source.contains("“") {
            result = result.replacingOccurrences(of: "“", with: "\"").replacingOccurrences(of: "”", with: "\"")
        }
        if !source.contains("\u{00A0}") { result = result.replacingOccurrences(of: "\u{00A0}", with: " ") }
        return result
    }

    /// Leaves the author's punctuation around a phrase as it was: "tomorow." → "tomorrow"
    /// becomes "tomorow" → "tomorrow".
    private static func keepingPunctuation(_ edit: TextDiff.Edit) -> TextDiff.Edit? {
        let isMark = { (c: Character) in c.isPunctuation && c != "'" && c != "’" || c.isWhitespace }
        let head = edit.original.prefix(while: isMark)
        let tail = edit.original.reversed().prefix(while: isMark).reversed()
        let core = edit.original.dropFirst(head.count).dropLast(tail.count)
        guard !core.isEmpty else { return nil }
        var replacement = Substring(edit.replacement)
        replacement = replacement.drop(while: isMark)
        while let last = replacement.last, isMark(last) { replacement.removeLast() }
        guard core != replacement else { return nil }
        return .init(
            range: NSRange(location: edit.range.location + String(head).utf16.count, length: String(core).utf16.count),
            original: String(core), replacement: String(replacement)
        )
    }

    private static func classify(
        _ edit: TextDiff.Edit, in sentence: String, options: CheckOptions, isMisspelled: (String) -> Bool
    ) -> (category: ErrorCategory, title: String)? {
        let words = { (s: String) in TextDiff.tokenize(s).filter(\.isWord).map(\.text) }
        let before = words(edit.original), after = words(edit.replacement)

        if before == after {
            return options.flagsPunctuation ? (.punctuation, "Fix the punctuation") : nil
        }
        if before.map({ $0.lowercased() }) == after.map({ $0.lowercased() }) {
            // Lowercase sentence starts are a style choice in chat.
            let isStart = edit.range.location == 0 && before.first != "i"
            return isStart ? nil : (.grammar, "Fix the capitalization")
        }
        if before.count == 1, isMisspelled(edit.original) { return (.spelling, "Correct your spelling") }
        if after.count < before.count {
            let repeated = zip(before, before.dropFirst()).contains { $0.lowercased() == $1.lowercased() }
            if repeated { return (.grammar, "Remove the repeated word") }
            if TextDiff.matches(before, after).count == after.count { return (.grammar, "Remove the extra word") }
        }
        if after.count > before.count, TextDiff.matches(before, after).count == before.count {
            return (.grammar, "Add the missing word")
        }
        return (.grammar, "Correct your grammar")
    }
}
