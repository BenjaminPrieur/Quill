import Foundation

/// Word-level diff that turns "original vs corrected text" into minimal, self-contained edits.
public enum TextDiff {
    public struct Edit: Equatable, Sendable {
        public var range: NSRange
        public var original: String
        public var replacement: String
    }

    struct Token: Equatable {
        let text: String
        let location: Int
        var length: Int { text.utf16.count }
        var isSpace: Bool { text.allSatisfy(\.isWhitespace) }
        var isWord: Bool { text.contains { $0.isLetter || $0.isNumber } }
    }

    private static let tokenPattern = try! NSRegularExpression(
        pattern: #"[\p{L}\p{M}\p{N}]+(?:['’-][\p{L}\p{M}\p{N}]+)*|\s+|[^\s]"#
    )

    static func tokenize(_ text: String) -> [Token] {
        let ns = text as NSString
        return tokenPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            Token(text: ns.substring(with: $0.range), location: $0.range.location)
        }
    }

    /// Share of the original's words that survive in the corrected text, 0...1.
    public static func similarity(_ original: String, _ corrected: String) -> Double {
        let a = tokenize(original).filter(\.isWord).map { $0.text.lowercased() }
        let b = tokenize(corrected).filter(\.isWord).map { $0.text.lowercased() }
        guard max(a.count, b.count) > 0 else { return 1 }
        return Double(matches(a, b).count) / Double(max(a.count, b.count))
    }

    /// True for the same letters in another order ("knwo" and "know"): almost surely a typo.
    public static func isTransposition(_ a: String, _ b: String) -> Bool {
        let a = a.lowercased(), b = b.lowercased()
        return a != b && a.count >= 3 && a.sorted() == b.sorted()
    }

    static func letterSimilarity(_ original: String, _ corrected: String) -> Double {
        let a = original.lowercased().map(String.init), b = corrected.lowercased().map(String.init)
        guard max(a.count, b.count) > 0 else { return 1 }
        return Double(matches(a, b).count) / Double(max(a.count, b.count))
    }

    public static func edits(from original: String, to corrected: String) -> [Edit] {
        let old = tokenize(original)
        let new = tokenize(corrected)
        let pairs = matches(old.map(\.text), new.map(\.text))

        // Gaps between matched tokens are the raw changes.
        var gaps: [(old: Range<Int>, new: Range<Int>)] = []
        var i = 0, j = 0
        for (a, b) in pairs + [(old.count, new.count)] {
            if i < a || j < b { gaps.append((i..<a, j..<b)) }
            i = a + 1
            j = b + 1
        }

        // Changes separated only by a space belong to the same phrase.
        var merged: [(old: Range<Int>, new: Range<Int>)] = []
        for gap in gaps {
            if let last = merged.last,
               old[last.old.upperBound..<gap.old.lowerBound].allSatisfy(\.isSpace) {
                merged[merged.count - 1] = (last.old.lowerBound..<gap.old.upperBound,
                                            last.new.lowerBound..<gap.new.upperBound)
            } else {
                merged.append(gap)
            }
        }

        return merged.compactMap { edit(for: $0, old: old, new: new, original: original) }
    }

    private static func edit(
        for gap: (old: Range<Int>, new: Range<Int>), old: [Token], new: [Token], original: String
    ) -> Edit? {
        var (o, n) = gap

        // A pure insertion or deletion has nothing to underline: borrow a neighbouring word.
        // Matched neighbours are identical on both sides, so both ranges grow together.
        let hasWord = { (tokens: ArraySlice<Token>) in tokens.contains(where: \.isWord) }
        let touchesPunctuation = !hasWord(old[o]) && !hasWord(new[n])
        if !hasWord(old[o]) || new[n].allSatisfy(\.isSpace) {
            var lower = (o.lowerBound, n.lowerBound)
            while lower.0 > 0, lower.1 > 0 {
                lower = (lower.0 - 1, lower.1 - 1)
                if old[lower.0].isWord { break }
            }
            if lower.0 < o.lowerBound, old[lower.0].isWord, old[lower.0] ~= new[lower.1] {
                o = lower.0..<o.upperBound
                n = lower.1..<n.upperBound
            } else if !touchesPunctuation || o.isEmpty {
                var upper = (o.upperBound, n.upperBound)
                while upper.0 < old.count, upper.1 < new.count {
                    upper = (upper.0 + 1, upper.1 + 1)
                    if old[upper.0 - 1].isWord { break }
                }
                o = o.lowerBound..<upper.0
                n = n.lowerBound..<upper.1
            }
        }

        // Never include the whitespace around the phrase.
        while let first = old[o].first, first.isSpace, let f = new[n].first, f.isSpace {
            o = (o.lowerBound + 1)..<o.upperBound
            n = (n.lowerBound + 1)..<n.upperBound
        }
        while let last = old[o].last, last.isSpace, let l = new[n].last, l.isSpace {
            o = o.lowerBound..<(o.upperBound - 1)
            n = n.lowerBound..<(n.upperBound - 1)
        }
        guard !o.isEmpty else { return nil }

        let start = old[o.lowerBound].location
        let end = old[o.upperBound - 1].location + old[o.upperBound - 1].length
        let range = NSRange(location: start, length: end - start)
        let source = (original as NSString).substring(with: range)
        let replacement = new[n].map(\.text).joined()
        guard source != replacement else { return nil }
        return Edit(range: range, original: source, replacement: replacement)
    }

    /// Longest common subsequence as index pairs.
    static func matches(_ a: [String], _ b: [String]) -> [(Int, Int)] {
        var table = [[Int32]](repeating: [Int32](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var result: [(Int, Int)] = []
        var i = 0, j = 0
        while i < a.count, j < b.count {
            if a[i] == b[j] {
                result.append((i, j)); i += 1; j += 1
            } else if table[i + 1][j] >= table[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return result
    }
}

private func ~= (lhs: TextDiff.Token, rhs: TextDiff.Token) -> Bool { lhs.text == rhs.text }
