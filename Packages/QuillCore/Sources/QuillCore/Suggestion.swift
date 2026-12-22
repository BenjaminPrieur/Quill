import Foundation

/// A proposed edit. `range` is in UTF-16 units, matching the Accessibility API.
public struct Suggestion: Identifiable, Equatable, Sendable {
    public enum Source: Sendable { case speller, model }

    /// Stable across rechecks: same edit, same occurrence → same id.
    public internal(set) var id: String
    public internal(set) var range: NSRange
    public let original: String
    /// Best candidate first. An empty string means "delete".
    public let replacements: [String]
    public let category: ErrorCategory
    public let title: String
    public let source: Source

    public init(
        range: NSRange,
        original: String,
        replacements: [String],
        category: ErrorCategory,
        title: String,
        source: Source
    ) {
        self.range = range
        self.original = original
        self.replacements = replacements
        self.category = category
        self.title = title
        self.source = source
        self.id = Self.key(original, replacements.first ?? "")
    }

    public var key: String { Self.key(original, replacements.first ?? "") }

    private static func key(_ original: String, _ replacement: String) -> String {
        "\(original)\u{1F}\(replacement)"
    }

    func shifted(by offset: Int) -> Suggestion {
        var copy = self
        copy.range.location += offset
        return copy
    }
}
