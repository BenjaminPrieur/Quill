import Foundation

/// The text of one field plus everything known about it. Results are cached per sentence,
/// so an edit only invalidates the sentence it touches.
public struct Document: Sendable {
    public struct SpellerResult: Sendable {
        public var suggestions: [Suggestion]
        /// Words the speller would auto-correct, not merely doubt.
        public var confident: Set<String>
        public init(suggestions: [Suggestion], confident: Set<String>) {
            self.suggestions = suggestions
            self.confident = confident
        }
    }

    private struct Entry {
        var speller: SpellerResult?
        var model: [Suggestion]?
        var clarity: Suggestion??
        /// Still-valid suggestions from the previous wording, shown until a recheck lands.
        var carried: [Suggestion] = []
    }

    public private(set) var text = ""
    public private(set) var sentences: [Sentence] = []
    private var entries: [String: Entry] = [:]

    public init() {}

    public mutating func update(text newText: String) {
        guard newText != text else { return }
        let shown = suggestions(dismissed: [])
        let splice = Splice(from: text, to: newText)
        text = newText
        sentences = SentenceSplitter.split(newText)

        let live = Set(sentences.map(\.text))
        if entries.count > 400 { entries = entries.filter { live.contains($0.key) } }

        let ns = newText as NSString
        for sentence in sentences where entries[sentence.text]?.model == nil {
            let carried = shown.compactMap { suggestion -> Suggestion? in
                guard suggestion.category != .rephrase,
                      let range = splice.rebase(suggestion.range),
                      range.location >= sentence.range.location,
                      NSMaxRange(range) <= NSMaxRange(sentence.range),
                      ns.substring(with: range) == suggestion.original,
                      isWholeWord(range, in: ns) else { return nil }
                var moved = suggestion
                moved.range = NSRange(location: range.location - sentence.range.location, length: range.length)
                return moved
            }
            entries[sentence.text, default: Entry()].carried = carried
        }
    }

    /// False when letters were typed right against the range, making it a different word.
    private func isWholeWord(_ range: NSRange, in text: NSString) -> Bool {
        let isLetter = { (index: Int) -> Bool in
            guard index >= 0, index < text.length, let scalar = Unicode.Scalar(text.character(at: index)) else { return false }
            return CharacterSet.alphanumerics.contains(scalar)
        }
        return !(isLetter(range.location - 1) && isLetter(range.location))
            && !(isLetter(NSMaxRange(range) - 1) && isLetter(NSMaxRange(range)))
    }

    // MARK: - Results

    public mutating func setSpeller(_ result: SpellerResult, for sentence: String) {
        entries[sentence, default: Entry()].speller = result
    }

    public mutating func setModel(_ suggestions: [Suggestion], for sentence: String) {
        entries[sentence, default: Entry()].model = suggestions
        entries[sentence]?.carried = []
    }

    public mutating func setClarity(_ suggestion: Suggestion?, for sentence: String) {
        entries[sentence, default: Entry()].clarity = .some(suggestion)
    }

    public func spellerSuggestions(for sentence: String) -> [Suggestion] {
        entries[sentence]?.speller?.suggestions ?? []
    }

    public mutating func invalidate() { entries.removeAll() }

    // MARK: - Work left to do

    public var needingSpeller: [Sentence] { sentences.filter { entries[$0.text]?.speller == nil } }

    /// Closest to the caret first, so the sentence being written gets answers soonest.
    public func needingModel(near caret: Int) -> [Sentence] {
        pending(near: caret) { entries[$0.text]?.model == nil }
    }

    /// Only clean, long sentences are worth tightening.
    public func needingClarity(near caret: Int) -> [Sentence] {
        pending(near: caret) {
            guard let entry = entries[$0.text], entry.clarity == nil, let model = entry.model, model.isEmpty else { return false }
            return TextDiff.tokenize($0.text).filter(\.isWord).count >= 14
        }
    }

    private func pending(near caret: Int, where predicate: (Sentence) -> Bool) -> [Sentence] {
        var seen = Set<String>()
        return sentences
            .filter { predicate($0) && seen.insert($0.text).inserted }
            .sorted { distance($0.range, caret) < distance($1.range, caret) }
    }

    private func distance(_ range: NSRange, _ caret: Int) -> Int {
        if caret < range.location { return range.location - caret }
        return max(0, caret - NSMaxRange(range))
    }

    // MARK: - Assembly

    /// - Parameter typingCaret: set while the user is typing, to leave the current word alone.
    public func suggestions(dismissed: Set<String>, typingCaret: Int? = nil) -> [Suggestion] {
        var occurrences: [String: Int] = [:]
        var result: [Suggestion] = []
        for sentence in sentences {
            guard let entry = entries[sentence.text] else { continue }
            var found = SuggestionBuilder.merge(
                speller: entry.speller?.suggestions ?? [],
                model: entry.model,
                confident: entry.speller?.confident ?? []
            )
            if entry.model == nil, !entry.carried.isEmpty {
                // What the model already said about unchanged words beats the speller's first guess.
                found = entry.carried + found.filter { hit in
                    !entry.carried.contains { NSIntersectionRange($0.range, hit.range).length > 0 }
                }
            }
            if found.isEmpty, case .some(.some(let clarity)) = entry.clarity { found = [clarity] }

            for suggestion in found.sorted(by: { $0.range.location < $1.range.location }) {
                var placed = suggestion.shifted(by: sentence.range.location)
                guard !dismissed.contains(placed.key) else { continue }
                if let typingCaret, NSMaxRange(placed.range) == typingCaret { continue }
                let index = occurrences[placed.key, default: 0]
                occurrences[placed.key] = index + 1
                placed.id = "\(placed.key)\u{1F}\(index)"
                result.append(placed)
            }
        }
        return result
    }
}

/// The single changed span between two versions of a text.
public struct Splice: Equatable, Sendable {
    public let old: NSRange
    public let newLength: Int

    public init(from old: String, to new: String) {
        let a = Array(old.utf16), b = Array(new.utf16)
        let limit = min(a.count, b.count)
        var prefix = 0
        while prefix < limit, a[prefix] == b[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < limit - prefix, a[a.count - 1 - suffix] == b[b.count - 1 - suffix] { suffix += 1 }
        self.old = NSRange(location: prefix, length: a.count - prefix - suffix)
        self.newLength = b.count - prefix - suffix
    }

    /// Where a range of the old text lives in the new text, or nil if the edit touched its inside.
    public func rebase(_ range: NSRange) -> NSRange? {
        if NSMaxRange(range) <= old.location { return range }
        if range.location >= NSMaxRange(old) {
            return NSRange(location: range.location + newLength - old.length, length: range.length)
        }
        return nil
    }
}
