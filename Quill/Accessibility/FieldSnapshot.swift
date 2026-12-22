import AppKit

/// One text field at one moment. All frames use the Accessibility origin (top left).
struct FieldSnapshot: Sendable, Equatable {
    let element: AXElement
    let pid: pid_t
    let text: String
    let selection: NSRange?
    let frame: CGRect
    /// The part of the field that is actually on screen inside its scroll areas and window.
    let visibleFrame: CGRect
    let isWeb: Bool

    var caret: Int { selection.map(NSMaxRange) ?? text.utf16.count }

    var selectedText: String? {
        guard let selection, selection.length > 0, NSMaxRange(selection) <= text.utf16.count else { return nil }
        return (text as NSString).substring(with: selection)
    }
}

enum ScreenSpace {
    /// Accessibility measures from the top of the primary display, AppKit from its bottom.
    @MainActor
    static func toAppKit(_ rect: CGRect) -> NSRect {
        let height = NSScreen.screens.first?.frame.height ?? 0
        return NSRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }

    @MainActor
    static func screen(containing rect: NSRect) -> NSScreen? {
        NSScreen.screens.max {
            area($0.frame.intersection(rect)) < area($1.frame.intersection(rect))
        }
    }

    private static func area(_ rect: NSRect) -> CGFloat { rect.isNull ? 0 : rect.width * rect.height }
}
