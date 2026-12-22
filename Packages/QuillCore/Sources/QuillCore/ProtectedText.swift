import Foundation

/// Finds spans that must never be corrected: links, handles, code, paths.
public enum ProtectedText {
    private static let patterns: [NSRegularExpression] = [
        #"`[^`\n]+`"#,
        #"\b[a-zA-Z][a-zA-Z0-9+.-]*://\S+"#,
        #"\b(?:www\.)?[\w-]+(?:\.[\w-]+)*\.(?:com|org|net|io|dev|app|fr|co|ai|tech)(?:/\S*)?\b"#,
        #"[\w.+-]+@[\w-]+\.[\w.-]+"#,
        #"(?<!\w)[@#][\w.-]+"#,
        #"(?<!\w):[a-z0-9_+-]+:"#,
        #"(?<!\w)(?:~|\.{1,2})?/[\w.-]+(?:/[\w.-]+)+"#,
        #"\b\w+(?:_\w+)+\b"#,
        #"\b[a-z]+[A-Z]\w*\b"#,
        #"\b\w*\d\w*\b"#,
        #"\b[\w-]+\.(?:swift|js|ts|tsx|py|rb|json|md|yml|yaml|html|css|sh|txt|pdf|png)\b"#
    ].map { try! NSRegularExpression(pattern: $0) }

    public static func ranges(in text: String) -> [NSRange] {
        let full = NSRange(location: 0, length: text.utf16.count)
        return patterns.flatMap { $0.matches(in: text, range: full).map(\.range) }
    }

    /// True for text that reads as code or data rather than prose.
    public static func looksLikeCode(_ text: String) -> Bool {
        let scalars = text.unicodeScalars.filter { !CharacterSet.whitespaces.contains($0) }
        guard !scalars.isEmpty else { return true }
        let letters = scalars.filter { CharacterSet.letters.contains($0) }.count
        if Double(letters) / Double(scalars.count) < 0.6 { return true }
        return text.hasSuffix("{") || text.hasSuffix(";") || text.hasPrefix("$ ") || text.contains("=>") || text.contains("()")
    }
}
