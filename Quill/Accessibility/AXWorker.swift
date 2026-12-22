import ApplicationServices
import QuillCore

/// Runs every Accessibility call on its own queue, so a slow app never blocks Quill's UI.
actor AXWorker {
    private let queue = DispatchSerialQueue(label: "com.bprieur.Quill.accessibility", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    static let maximumLength = 50_000

    private struct Context {
        let element: AXElement
        let isWeb: Bool
        let clips: [AXElement]
    }

    private struct LeafMap {
        let element: AXElement
        let text: String
        let leaves: [AXElement]
        let segments: [LeafAligner.Segment]
    }

    private var context: Context?
    private var leafMap: LeafMap?

    // MARK: - Reading the focused field

    /// Electron builds its accessibility tree only when asked to.
    func wake(pid: pid_t) {
        AXElement.application(pid).set("AXManualAccessibility", kCFBooleanTrue)
    }

    /// - Parameters:
    ///   - app: the app's name, for the log.
    ///   - kept: a field to read when no text field is focused.
    func readField(pid: pid_t, app: String, keeping kept: AXElement? = nil) -> FieldSnapshot? {
        if let field = readFocusedField(pid: pid, app: app) { return field }
        guard let kept, let field = read(kept, pid: pid, app: app) else { return nil }
        Diagnostics.log.write(
            .info, "Field", "\(app): focus was lost, kept the field for the open panel", atMostEvery: Diagnostics.repeatInterval
        )
        return field
    }

    private func readFocusedField(pid: pid_t, app: String) -> FieldSnapshot? {
        let focused = AXElement.application(pid).read(kAXFocusedUIElementAttribute)
        guard let element = focused.value.flatMap(AXElement.init(value:)) else {
            // No focused element is normal. An app that does not answer is not.
            if [.cannotComplete, .apiDisabled, .failure, .notImplemented].contains(focused.status) {
                logProblem("Field", "\(app): no answer about the focused element (AXError \(focused.status.rawValue))")
            }
            return nil
        }
        return read(element, pid: pid, app: app)
    }

    private func read(_ element: AXElement, pid: pid_t, app: String) -> FieldSnapshot? {
        guard let context = context(for: element) else { return nil }
        let value = element.read(kAXValueAttribute)
        guard var text = value.value as? String else {
            // A field that was just removed is not a problem.
            if value.status != .invalidUIElement {
                logProblem("Field", "\(app): text field without readable text (AXError \(value.status.rawValue))")
            }
            return nil
        }
        guard text.utf16.count <= Self.maximumLength else {
            logProblem("Field", "\(app): text is longer than \(Self.maximumLength) characters")
            return nil
        }
        guard let frame = element.frame else {
            logProblem("Field", "\(app): text field without a position")
            return nil
        }
        guard frame.width > 40, frame.height > 10 else { return nil }

        // Some web editors expose their placeholder as the value.
        if let placeholder = element.string(kAXPlaceholderValueAttribute), placeholder == text { text = "" }

        let visible = context.clips.compactMap(\.frame).reduce(frame) { $0.intersection($1) }
        return FieldSnapshot(
            element: element, pid: pid, text: text,
            selection: element.range(kAXSelectedTextRangeAttribute),
            frame: frame, visibleFrame: visible.isNull ? .zero : visible, isWeb: context.isWeb
        )
    }

    private func logProblem(_ area: String, _ message: String) {
        Diagnostics.log.write(.warning, area, message, atMostEvery: Diagnostics.repeatInterval)
    }

    private func context(for element: AXElement) -> Context? {
        if let context, context.element == element { return context }
        guard let role = element.role else { return nil }
        let subrole = element.subrole
        guard [kAXTextAreaRole, kAXTextFieldRole, kAXComboBoxRole].contains(role),
              subrole != kAXSecureTextFieldSubrole, subrole != kAXSearchFieldSubrole else { return nil }

        var isWeb = false
        var clips: [AXElement] = []
        var ancestor = element.parent
        var depth = 0
        while let current = ancestor, depth < 80 {
            switch current.role {
            case "AXWebArea": isWeb = true; clips.append(current)
            case kAXScrollAreaRole: clips.append(current)
            case kAXWindowRole, kAXSheetRole: clips.append(current); depth = 80
            default: break
            }
            ancestor = current.parent
            depth += 1
        }
        // Single-line native fields are search boxes, address bars and file names, not prose.
        if !isWeb, role != kAXTextAreaRole { return nil }
        let result = Context(element: element, isWeb: isWeb, clips: clips)
        context = result
        return result
    }

    // MARK: - Geometry

    /// Line-by-line rectangles for each range. An empty array means "position unknown".
    func rects(for ranges: [NSRange], in field: FieldSnapshot, app: String) -> [[CGRect]] {
        guard !ranges.isEmpty else { return [] }
        let clip = field.visibleFrame.insetBy(dx: -1, dy: -1)
        return ranges.map { range in
            let found = direct(range, field) ?? viaLeaves(range, field)
            // Checked before clipping: text scrolled out of view does have a position.
            if found.isEmpty {
                logProblem("Underlines", "\(app): no position for a suggestion (\(field.isWeb ? "web" : "native") field)")
            }
            return found.filter { clip.contains(CGPoint(x: $0.midX, y: $0.midY)) }
        }
    }

    private func direct(_ range: NSRange, _ field: FieldSnapshot) -> [CGRect]? {
        lines(range, text: field.text) { field.element.bounds(for: $0) }
    }

    private func viaLeaves(_ range: NSRange, _ field: FieldSnapshot) -> [CGRect] {
        guard field.isWeb else { return [] }
        let map = leafMap(for: field)
        let rects = LeafAligner.slices(of: range, in: map.segments).flatMap { slice -> [CGRect] in
            let leaf = map.leaves[slice.leaf]
            let text = leaf.string(kAXValueAttribute) ?? ""
            return lines(slice.range, text: text) { leaf.bounds(for: $0) } ?? []
        }
        return Self.mergeLines(rects)
    }

    /// Splits a wrapped range into one rectangle per line.
    private func lines(_ range: NSRange, text: String, bounds: (NSRange) -> CGRect?) -> [CGRect]? {
        guard let whole = bounds(range) else { return nil }
        guard range.length > 1, let first = bounds(NSRange(location: range.location, length: 1)),
              whole.height > first.height * 1.5 else { return [whole] }
        let words = TextChunks.words(in: range, of: text).compactMap(bounds)
        return words.isEmpty ? [whole] : Self.mergeLines(words)
    }

    static func mergeLines(_ rects: [CGRect]) -> [CGRect] {
        rects.reduce(into: []) { result, rect in
            if let last = result.last, abs(last.midY - rect.midY) < min(last.height, rect.height) / 2 {
                result[result.count - 1] = last.union(rect)
            } else {
                result.append(rect)
            }
        }
    }

    private func leafMap(for field: FieldSnapshot) -> LeafMap {
        if let leafMap, leafMap.element == field.element, leafMap.text == field.text { return leafMap }
        var leaves: [AXElement] = []
        var texts: [String] = []
        var visited = 0
        func visit(_ element: AXElement) {
            for child in element.children where visited < 3_000 {
                visited += 1
                if child.role == kAXStaticTextRole {
                    leaves.append(child)
                    texts.append(child.string(kAXValueAttribute) ?? "")
                } else {
                    visit(child)
                }
            }
        }
        visit(field.element)
        let map = LeafMap(
            element: field.element, text: field.text, leaves: leaves,
            segments: LeafAligner.align(leaves: texts, in: field.text)
        )
        leafMap = map
        return map
    }
}
