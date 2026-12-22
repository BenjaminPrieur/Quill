import AppKit
import QuillCore

struct OverlayMark: Equatable {
    let suggestion: Suggestion
    /// One per line, origin at the top left of the primary display.
    let rects: [CGRect]
}

/// Draws every underline of one field.
final class UnderlineView: NSView {
    struct Line: Equatable {
        let id: String
        let rect: NSRect
        let category: ErrorCategory
    }

    var lines: [Line] = [] { didSet { if lines != oldValue { needsDisplay = true } } }
    var highlighted: String? { didSet { if highlighted != oldValue { needsDisplay = true } } }

    override func draw(_ dirtyRect: NSRect) {
        for line in lines {
            let color = line.category.nsColor
            if line.id == highlighted {
                color.withAlphaComponent(0.16).setFill()
                NSBezierPath(roundedRect: line.rect.insetBy(dx: -1, dy: -1), xRadius: 3, yRadius: 3).fill()
            }
            let thickness: CGFloat = line.id == highlighted ? 2.5 : 2
            color.withAlphaComponent(0.9).setFill()
            let bar = NSRect(x: line.rect.minX, y: line.rect.minY - 1, width: line.rect.width, height: thickness)
            NSBezierPath(roundedRect: bar, xRadius: thickness / 2, yRadius: thickness / 2).fill()
        }
    }
}
