import AppKit
import QuillCore

/// Instant spelling and basic grammar from macOS, about 10 ms per sentence.
@MainActor
final class SpellEngine {
    private let checker = NSSpellChecker.shared
    private let tag = NSSpellChecker.uniqueSpellDocumentTag()

    func check(_ sentence: String, language: String?, options: CheckOptions) -> Document.SpellerResult {
        let ns = sentence as NSString
        let full = NSRange(location: 0, length: ns.length)
        let types: NSTextCheckingResult.CheckingType = [.spelling, .grammar, .correction]
        var checkOptions: [NSSpellChecker.OptionKey: Any] = [:]
        if let language { checkOptions[.orthography] = NSOrthography.defaultOrthography(forLanguage: language) }

        let results = checker.check(
            sentence, range: full, types: types.rawValue, options: checkOptions,
            inSpellDocumentWithTag: tag, orthography: nil, wordCount: nil
        )
        let protected = ProtectedText.ranges(in: sentence)
        func isAllowed(_ range: NSRange) -> Bool {
            NSMaxRange(range) <= ns.length && range.length > 0
                && !protected.contains { NSIntersectionRange($0, range).length > 0 }
                && !options.dictionary.contains(ns.substring(with: range).lowercased())
        }

        var found: [Suggestion] = []
        var confident = Set<String>()
        func add(_ range: NSRange, _ replacements: [String], _ category: ErrorCategory, _ title: String) {
            guard isAllowed(range), !replacements.isEmpty,
                  !found.contains(where: { NSIntersectionRange($0.range, range).length > 0 }) else { return }
            found.append(Suggestion(
                range: range, original: ns.substring(with: range), replacements: Array(replacements.prefix(3)),
                category: category, title: title, source: .speller
            ))
        }

        let corrections = results.filter { $0.resultType == .correction }
        for result in results where result.resultType == .grammar {
            for detail in result.grammarDetails ?? [] {
                guard let inner = (detail["NSGrammarRange"] as? NSValue)?.rangeValue,
                      let fixes = detail["NSGrammarCorrections"] as? [String] else { continue }
                let range = NSRange(location: result.range.location + inner.location, length: inner.length)
                guard isAllowed(range) else { continue }
                confident.insert(ns.substring(with: range))
                add(range, fixes, .grammar, "Correct your grammar")
            }
        }
        for result in results where result.resultType == .spelling {
            let correction = corrections.first { $0.range == result.range }?.replacementString
            let guesses = checker.guesses(
                forWordRange: result.range, in: sentence, language: language, inSpellDocumentWithTag: tag
            ) ?? []
            let swapped = guesses.first { TextDiff.isTransposition($0, ns.substring(with: result.range)) }
            if correction != nil || swapped != nil { confident.insert(ns.substring(with: result.range)) }
            add(result.range, ([correction, swapped].compactMap { $0 } + guesses).uniqued(), .spelling, "Correct your spelling")
        }
        for result in corrections {
            guard let replacement = result.replacementString else { continue }
            confident.insert(ns.substring(with: result.range))
            add(result.range, [replacement], .spelling, "Correct your spelling")
        }
        return .init(suggestions: found.sorted { $0.range.location < $1.range.location }, confident: confident)
    }

    func isMisspelled(_ word: String, language: String?) -> Bool {
        checker.checkSpelling(
            of: word, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: tag, wordCount: nil
        ).length > 0
    }
}

extension Sequence where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
