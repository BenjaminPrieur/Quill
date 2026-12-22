import NaturalLanguage

enum LanguageDetector {
    /// Language code of the text, or nil when it is too short to tell.
    static func detect(_ text: String, allowed: [String]) -> String? {
        let recognizer = NLLanguageRecognizer()
        if !allowed.isEmpty { recognizer.languageConstraints = allowed.map { NLLanguage($0) } }
        recognizer.processString(text)
        guard let best = recognizer.languageHypotheses(withMaximum: 1).first, best.value > 0.6 else { return nil }
        return best.key.rawValue
    }
}
