import Foundation

/// Maps the text nodes of a web field onto the field's full text. Chromium reports exact
/// positions only for text nodes, never for the rich-text field itself.
public enum LeafAligner {
    public struct Segment: Equatable, Sendable {
        /// Index of the text node.
        public let leaf: Int
        /// Where that node's text sits in the full text.
        public let range: NSRange
    }

    public static func align(leaves: [String], in text: String) -> [Segment] {
        let haystack = normalize(text) as NSString
        var cursor = 0
        var segments: [Segment] = []
        for (index, leaf) in leaves.enumerated() {
            let needle = normalize(leaf)
            let length = needle.utf16.count
            guard length > 0, cursor + length <= haystack.length else { continue }
            let found = haystack.range(
                of: needle, options: .literal,
                range: NSRange(location: cursor, length: haystack.length - cursor)
            )
            guard found.location != NSNotFound else { continue }
            let gap = haystack.substring(with: NSRange(location: cursor, length: found.location - cursor))
            // A short node found past real text is probably a different occurrence.
            if length < 8, gap.contains(where: { $0.isLetter || $0.isNumber }) { continue }
            segments.append(Segment(leaf: index, range: found))
            cursor = NSMaxRange(found)
        }
        return segments
    }

    /// The parts of `range` covered by each node, in node-local offsets.
    public static func slices(of range: NSRange, in segments: [Segment]) -> [(leaf: Int, range: NSRange)] {
        segments.compactMap { segment in
            let hit = NSIntersectionRange(segment.range, range)
            guard hit.length > 0 else { return nil }
            return (segment.leaf, NSRange(location: hit.location - segment.range.location, length: hit.length))
        }
    }

    private static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00A0}", with: " ")
    }
}
