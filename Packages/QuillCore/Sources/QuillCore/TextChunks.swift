import Foundation

public enum TextChunks {
    /// Splits text for synthetic key events, which carry about 20 UTF-16 units each.
    /// Characters are never cut in half.
    public static func split(_ text: String, limit: Int = 18) -> [String] {
        var chunks: [String] = []
        var current = ""
        for character in text {
            if !current.isEmpty, current.utf16.count + String(character).utf16.count > limit {
                chunks.append(current)
                current = ""
            }
            current.append(character)
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }

    /// Word ranges inside `range`, used to underline text that wraps over several lines.
    public static func words(in range: NSRange, of text: String) -> [NSRange] {
        let ns = text as NSString
        guard NSMaxRange(range) <= ns.length else { return [] }
        var result: [NSRange] = []
        var start: Int?
        for index in range.location..<NSMaxRange(range) {
            let isSpace = Unicode.Scalar(ns.character(at: index)).map { CharacterSet.whitespacesAndNewlines.contains($0) } ?? false
            if isSpace {
                if let s = start { result.append(NSRange(location: s, length: index - s)); start = nil }
            } else if start == nil {
                start = index
            }
        }
        if let s = start { result.append(NSRange(location: s, length: NSMaxRange(range) - s)) }
        return result
    }
}
