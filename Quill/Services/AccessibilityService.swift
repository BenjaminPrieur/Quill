import AppKit
import ApplicationServices

/// Snapshot of the focused text element at extraction time.
/// Saved before the async Ollama call so it remains valid for overlay positioning.
struct TextElementSnapshot {
    let element: AXUIElement
    let fullText: String
    let elementFrame: CGRect?
    let supportsBoundsForRange: Bool
}

@MainActor
@Observable
final class AccessibilityService {
    private(set) var isAccessibilityGranted = false
    private(set) var currentText = ""
    /// Snapshot of the element captured at text extraction time.
    private(set) var lastSnapshot: TextElementSnapshot?
    private var globalMonitor: Any?
    private var debounceTask: Task<Void, Never>?
    private var lastExtractedText = ""

    /// Apps to exclude from monitoring (by bundle identifier)
    var blacklistedBundleIDs: Set<String> = [
        "com.apple.Terminal",
        "com.apple.dt.Xcode",
        "com.microsoft.VSCode",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable"
    ]

    var onTextStabilized: ((String, String) -> Void)?

    var isMonitoring: Bool { globalMonitor != nil }

    private static let axTrustedKey = "AXTrustedCheckOptionPrompt" as CFString

    func checkPermission() -> Bool {
        let result = AXIsProcessTrusted()
        qlog("[AX] AXIsProcessTrusted = \(result)")
        isAccessibilityGranted = result
        return isAccessibilityGranted
    }

    func requestPermission() {
        let options = [Self.axTrustedKey: kCFBooleanTrue!] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
    }

    func startMonitoring() {
        guard isAccessibilityGranted else {
            qlog("[AX] Cannot start monitoring — accessibility not granted")
            return
        }
        stopMonitoring()

        qlog("[AX] Starting global key monitoring")
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyUp, .keyDown]) { [weak self] event in
            if event.type == .keyDown {
                guard event.modifierFlags.contains(.command) else { return }
            }
            Task { @MainActor in
                self?.handleKeyEvent()
            }
        }
        qlog("[AX] Global monitor created: \(globalMonitor != nil)")
    }

    func stopMonitoring() {
        if let monitor = globalMonitor {
            NSEvent.removeMonitor(monitor)
            globalMonitor = nil
        }
        debounceTask?.cancel()
        debounceTask = nil
    }

    private func handleKeyEvent() {
        debounceTask?.cancel()
        debounceTask = Task {
            try? await Task.sleep(for: .seconds(Constants.debounceInterval))
            guard !Task.isCancelled else { return }
            extractAndNotify()
        }
    }

    private func extractAndNotify() {
        let frontApp = NSWorkspace.shared.frontmostApplication
        let bundleID = frontApp?.bundleIdentifier ?? "unknown"

        if blacklistedBundleIDs.contains(bundleID) {
            return
        }

        guard let snapshot = extractFocusedTextSnapshot() else {
            qlog("[AX] No text from focused element in \(frontApp?.localizedName ?? bundleID)")
            return
        }

        let text = snapshot.fullText
        qlog("[AX] Extracted \(text.count) chars, boundsSupported=\(snapshot.supportsBoundsForRange), frame=\(snapshot.elementFrame?.debugDescription ?? "nil")")

        lastSnapshot = snapshot

        let paragraph = extractCurrentParagraph(from: text)
        guard paragraph.count >= Constants.minimumTextLength else {
            qlog("[AX] Text too short (\(paragraph.count) chars)")
            return
        }
        guard paragraph != lastExtractedText else { return }

        lastExtractedText = paragraph
        currentText = paragraph

        let appName = NSWorkspace.shared.frontmostApplication?.localizedName ?? "Unknown"
        qlog("[AX] Sending to grammar check from \(appName): '\(paragraph.prefix(60))...'")
        onTextStabilized?(paragraph, appName)
    }

    /// Extract text and create a snapshot with all positioning info captured NOW.
    private func extractFocusedTextSnapshot() -> TextElementSnapshot? {
        let systemWide = AXUIElementCreateSystemWide()

        var focusedElement: AnyObject?
        let focusResult = AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedElement
        )
        guard focusResult == .success, let element = focusedElement else { return nil }

        let axElement = element as! AXUIElement

        // Log the role for debugging
        var roleValue: AnyObject?
        AXUIElementCopyAttributeValue(axElement, kAXRoleAttribute as CFString, &roleValue)
        let role = roleValue as? String ?? "unknown"

        // Reject roles that are clearly not text input
        let nonTextRoles: Set<String> = [
            kAXButtonRole as String,
            kAXImageRole as String,
            kAXMenuRole as String,
            kAXMenuItemRole as String,
            kAXToolbarRole as String,
            kAXScrollBarRole as String,
            kAXTabGroupRole as String,
        ]
        if nonTextRoles.contains(role) {
            return nil
        }

        // Try to get text — this is the real test of whether it's a text element
        var textValue: AnyObject?
        let result = AXUIElementCopyAttributeValue(axElement, kAXValueAttribute as CFString, &textValue)
        guard result == .success, let text = textValue as? String, !text.isEmpty else {
            qlog("[AX] No text value from focused element (role: \(role))")
            return nil
        }

        qlog("[AX] Got text from element with role: \(role)")

        // Get element frame (always works)
        let frame = elementFrame(for: axElement)

        // Test if boundsForRange is supported (try range 0:1)
        let supportsBounds = testBoundsForRange(element: axElement)

        return TextElementSnapshot(
            element: axElement,
            fullText: text,
            elementFrame: frame,
            supportsBoundsForRange: supportsBounds
        )
    }

    private func elementFrame(for element: AXUIElement) -> CGRect? {
        var positionValue: AnyObject?
        var sizeValue: AnyObject?
        let posResult = AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionValue)
        let sizeResult = AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue)
        guard posResult == .success, sizeResult == .success else { return nil }

        var position = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(positionValue as! AXValue, .cgPoint, &position)
        AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)

        // AX top-left → AppKit bottom-left
        guard let screenHeight = NSScreen.main?.frame.height else {
            return CGRect(origin: position, size: size)
        }
        return CGRect(x: position.x, y: screenHeight - position.y - size.height, width: size.width, height: size.height)
    }

    private func testBoundsForRange(element: AXUIElement) -> Bool {
        var range = CFRange(location: 0, length: 1)
        guard let rangeValue = AXValueCreate(.cfRange, &range) else { return false }

        var boundsValue: AnyObject?
        let result = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeValue,
            &boundsValue
        )
        guard result == .success, let axValue = boundsValue else {
            qlog("[AX] boundsForRange test: NOT supported (error \(result.rawValue))")
            return false
        }

        // Verify the returned rect has real dimensions — some Electron apps
        // report success but return zero-size rects
        var rect = CGRect.zero
        guard AXValueGetValue(axValue as! AXValue, .cgRect, &rect),
              rect.width > 0, rect.height > 0 else {
            qlog("[AX] boundsForRange test: returns zero rect, treating as unsupported")
            return false
        }

        qlog("[AX] boundsForRange test: supported (\(rect))")
        return true
    }

    // MARK: - Text Bounds (using snapshot element)

    /// Get the screen rect for a text range using the saved snapshot element.
    func boundsForTextRange(location: Int, length: Int, in snapshot: TextElementSnapshot) -> CGRect? {
        var range = CFRange(location: location, length: length)
        guard let rangeValue = AXValueCreate(.cfRange, &range) else { return nil }

        var boundsValue: AnyObject?
        let result = AXUIElementCopyParameterizedAttributeValue(
            snapshot.element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeValue,
            &boundsValue
        )
        guard result == .success, let axValue = boundsValue else { return nil }

        var rect = CGRect.zero
        guard AXValueGetValue(axValue as! AXValue, .cgRect, &rect) else { return nil }

        qlog("[AX] boundsForRange raw: \(rect) for range \(location):\(length)")

        // Some apps return zero rects — treat as unsupported
        guard rect.width > 0, rect.height > 0 else { return nil }

        // AX top-left → AppKit bottom-left
        guard let screenHeight = NSScreen.main?.frame.height else { return rect }
        rect.origin.y = screenHeight - rect.origin.y - rect.height
        return rect
    }

    /// Find the CFRange of a substring within the snapshot's full text.
    func findSubstringRange(substring: String, in snapshot: TextElementSnapshot) -> CFRange? {
        guard let range = snapshot.fullText.range(of: substring) else { return nil }
        let nsRange = NSRange(range, in: snapshot.fullText)
        return CFRange(location: nsRange.location, length: nsRange.length)
    }

    /// Replace a text range in the focused element with new text.
    /// Uses AX API to select the range then set the selected text.
    func replaceText(in snapshot: TextElementSnapshot, range: CFRange, with replacement: String) -> Bool {
        let element = snapshot.element

        // Set the selection to the target range
        var axRange = range
        guard let rangeValue = AXValueCreate(.cfRange, &axRange) else { return false }

        let selectResult = AXUIElementSetAttributeValue(
            element,
            kAXSelectedTextRangeAttribute as CFString,
            rangeValue
        )
        guard selectResult == .success else {
            qlog("[AX] replaceText: failed to set selection (error \(selectResult.rawValue))")
            return false
        }

        // Replace the selected text
        let replaceResult = AXUIElementSetAttributeValue(
            element,
            kAXSelectedTextAttribute as CFString,
            replacement as CFTypeRef
        )
        guard replaceResult == .success else {
            qlog("[AX] replaceText: failed to set text (error \(replaceResult.rawValue))")
            return false
        }

        qlog("[AX] replaceText: replaced range \(range.location):\(range.length) with '\(replacement)'")
        return true
    }

    private func extractCurrentParagraph(from text: String) -> String {
        guard text.count > 500 else { return text }

        let paragraphs = text.components(separatedBy: "\n\n")
        if let last = paragraphs.last, !last.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return last.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return String(text.suffix(500))
    }
}
