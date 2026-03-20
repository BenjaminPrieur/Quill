import Foundation

enum Constants {
    static let ollamaBaseURL = URL(string: "http://127.0.0.1:11434")!
    static let ollamaModel = "qwen2.5:3b"
    static let debounceInterval: TimeInterval = 0.3
    static let healthCheckInterval: TimeInterval = 30.0
    static let minimumTextLength = 10
    static let maxRetries = 2

    static let grammarSystemPrompt = """
        Find spelling mistakes, grammar errors, and suggest rephrasing for awkward or unclear sentences.
        Only flag clear mistakes or genuinely improvable phrasing. Do NOT flag: contractions, informal style, or valid alternatives.

        JSON format: {"corrections": [{"original": "exact text from input", "corrected": "fixed or improved text", "explanation": "short reason", "category": "spelling|grammar|style|wordChoice|rephrase"}]}

        Use "rephrase" category when a phrase is grammatically correct but could be clearer, more concise, or more natural.
        No errors or non-English text: {"corrections": []}
        """
}
