import Foundation

/// Facts about a text that a rewrite must respect, read from the text rather than left to the model.
public enum RewriteHints {
    /// How a French text addresses its reader.
    public enum Address: Sendable { case tu, vous }

    /// Nil when the text addresses nobody, or uses both.
    public static func address(in text: String) -> Address? {
        let tu = text.contains(/(?i)\b(?:tu|te|toi|ton|ta|tes)\b|\bt['’]/)
        let vous = text.contains(/(?i)\b(?:vous|votre|vos)\b/)
        return tu == vous ? nil : tu ? .tu : .vous
    }

    /// Abbreviations and words with digits, such as "MR", "v2" or "12", in order and without repeats.
    public static func fixedTerms(in text: String, limit: Int = 12) -> [String] {
        // A text in capitals has no abbreviations to tell apart.
        let isShouting = !text.contains(where: \.isLowercase)
        var seen = Set<String>()
        return text.matches(of: /[\p{L}\p{N}]+(?:[.,:\/\-][\p{L}\p{N}]+)*/)
            .map { String($0.output) }
            .filter { term in
                let isAbbreviation = !isShouting && term.count >= 2 && term.count <= 6
                    && term.allSatisfy(\.isLetter) && term.allSatisfy(\.isUppercase)
                return (isAbbreviation || term.contains(where: \.isNumber)) && seen.insert(term).inserted
            }
            .prefix(limit).map { $0 }
    }
}
