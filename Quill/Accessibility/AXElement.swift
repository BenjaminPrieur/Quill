import ApplicationServices

/// Thin typed wrapper over `AXUIElement`. Calls are synchronous IPC to another process:
/// make them from `AXWorker`, never from the main actor.
struct AXElement: @unchecked Sendable, Equatable {
    let raw: AXUIElement

    static func application(_ pid: pid_t) -> AXElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.5)
        return AXElement(raw: element)
    }

    static func == (lhs: AXElement, rhs: AXElement) -> Bool { CFEqual(lhs.raw, rhs.raw) }

    // MARK: - Reading

    func value(_ attribute: String) -> CFTypeRef? { read(attribute).value }

    /// The value with the reason it is missing, for logging.
    func read(_ attribute: String) -> (value: CFTypeRef?, status: AXError) {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(raw, attribute as CFString, &value)
        return (status == .success ? value : nil, status)
    }

    func string(_ attribute: String) -> String? { value(attribute) as? String }

    func element(_ attribute: String) -> AXElement? {
        value(attribute).flatMap(Self.init(value:))
    }

    init?(value: CFTypeRef) {
        guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        raw = value as! AXUIElement
    }

    init(raw: AXUIElement) { self.raw = raw }

    var role: String? { string(kAXRoleAttribute) }
    var subrole: String? { string(kAXSubroleAttribute) }
    var parent: AXElement? { element(kAXParentAttribute) }

    var children: [AXElement] {
        (value(kAXChildrenAttribute) as? [AXUIElement] ?? []).map(AXElement.init)
    }

    func range(_ attribute: String) -> NSRange? {
        guard let value = value(attribute), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range), range.location >= 0, range.length >= 0 else { return nil }
        return NSRange(location: range.location, length: range.length)
    }

    /// Screen frame, origin at the top left of the primary display.
    var frame: CGRect? {
        guard let position = value(kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID(),
              let size = value(kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &rect.origin),
              AXValueGetValue(size as! AXValue, .cgSize, &rect.size) else { return nil }
        return rect
    }

    /// Nil when the app has no usable answer. Chromium reports success with an empty rect.
    func bounds(for range: NSRange) -> CGRect? {
        var cfRange = CFRange(location: range.location, length: range.length)
        guard let parameter = AXValueCreate(.cfRange, &cfRange) else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            raw, kAXBoundsForRangeParameterizedAttribute as CFString, parameter, &value
        ) == .success, let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(value as! AXValue, .cgRect, &rect), rect.width > 0, rect.height > 0 else { return nil }
        return rect
    }

    // MARK: - Writing

    func isSettable(_ attribute: String) -> Bool {
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(raw, attribute as CFString, &settable) == .success && settable.boolValue
    }

    @discardableResult
    func set(_ attribute: String, _ value: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(raw, attribute as CFString, value) == .success
    }

    @discardableResult
    func select(_ range: NSRange) -> Bool {
        var cfRange = CFRange(location: range.location, length: range.length)
        guard let value = AXValueCreate(.cfRange, &cfRange) else { return false }
        return set(kAXSelectedTextRangeAttribute, value)
    }
}
