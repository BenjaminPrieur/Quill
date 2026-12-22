import AppKit
import ApplicationServices
import QuillCore

enum ReplaceOutcome: Sendable, Equatable {
    case applied
    /// The text changed since the suggestion was made. Nothing was touched.
    case stale
    /// The app refused the edit. Nothing was touched.
    case refused
    /// The app changed the text, but not into what was asked for.
    case unverified
}

struct ReplaceResult: Sendable {
    let outcome: ReplaceOutcome
    /// The last method tried or the step that failed, for the log.
    let detail: String
}

extension AXWorker {
    /// Replaces `range`, but only if it still holds `original`, then re-reads the field to
    /// confirm. Apps often report success without changing anything, so results are never trusted.
    func replace(_ range: NSRange, original: String, with replacement: String, in field: FieldSnapshot) async -> ReplaceResult {
        let element = field.element
        guard let before = element.string(kAXValueAttribute),
              NSMaxRange(range) <= before.utf16.count,
              (before as NSString).substring(with: range) == original else { return ReplaceResult(outcome: .stale, detail: "text differs") }

        let caret = element.range(kAXSelectedTextRangeAttribute)
        element.set(kAXFocusedAttribute, kCFBooleanTrue)

        guard let offset = await select(range, expecting: original, in: before, element: element) else {
            if let caret { element.select(caret) }
            return ReplaceResult(outcome: .refused, detail: "could not select the text")
        }

        var method = "no usable method"
        let expected = (before as NSString).replacingCharacters(in: range, with: replacement)

        // 1. The native way. Keeps undo and formatting where it works; Chromium ignores it.
        if !field.isWeb {
            method = "set directly"
            element.set(kAXSelectedTextAttribute, replacement as CFString)
            await waitForChange(element, from: before, timeout: 0.25)
        }
        // 2. Type it into the target process. No clipboard, no app switch. Never types a line
        //    break: Return sends the message in most chat apps.
        let isShort = replacement.utf16.count <= 120 && !replacement.contains(where: \.isNewline)
        if element.string(kAXValueAttribute) == before, isShort {
            method = "typed"
            if replacement.isEmpty { press(51, pid: field.pid) } else { type(replacement, pid: field.pid) }
            await waitForChange(element, from: before, timeout: 0.6)
        }
        // 3. Paste, only if the text is still untouched and the right words are still selected.
        if element.string(kAXValueAttribute) == before, !replacement.isEmpty,
           Self.isSelected(original, in: element) {
            method = "pasted"
            await paste(replacement, pid: field.pid) { [self] in
                await waitForChange(element, from: before, timeout: 1.0)
            }
        }

        await settle(element, expected: expected)
        guard let after = element.string(kAXValueAttribute), after != before else {
            if let caret { element.select(caret) }
            return ReplaceResult(outcome: .refused, detail: "\(method), no change")
        }
        guard Self.matches(after, expected) else { return ReplaceResult(outcome: .unverified, detail: method) }
        restore(caret, offset: offset, replaced: range, newLength: replacement.utf16.count, element: element)
        return ReplaceResult(outcome: .applied, detail: method)
    }

    // MARK: - Selection

    /// Rich-text web fields count positions without the line breaks between paragraphs, so the
    /// selection is checked and corrected before anything is replaced. Returns the offset used.
    private func select(_ range: NSRange, expecting original: String, in text: String, element: AXElement) async -> Int? {
        let breaks = (text as NSString).substring(to: range.location).utf16.filter { $0 == 10 }.count
        var candidates = [0]
        if breaks > 0 { candidates += [-breaks] + (1..<min(breaks, 12)).map { -$0 } }
        // The same goes for breaks inside the range: the selection is then shorter than the text.
        let innerBreaks = original.utf16.filter { $0 == 10 }.count
        let lengths = innerBreaks > 0 ? [range.length, range.length - innerBreaks] : [range.length]
        let attempts = candidates.flatMap { offset in lengths.map { (offset, $0) } }
        for (offset, length) in attempts where range.location + offset >= 0 {
            guard element.select(NSRange(location: range.location + offset, length: length)) else { continue }
            for _ in 0..<6 {
                if Self.isSelected(original, in: element) {
                    // With an offset in play, the same word elsewhere could match by accident.
                    if offset == 0 && breaks == 0 || isUnambiguous(original, range, offset, text) { return offset }
                    break
                }
                try? await Task.sleep(for: .milliseconds(15))
            }
        }
        return nil
    }

    /// Exact for a single line. Across lines, apps disagree on how breaks are reported.
    private static func isSelected(_ original: String, in element: AXElement) -> Bool {
        guard let selected = element.string(kAXSelectedTextAttribute) else { return false }
        if selected == original { return true }
        guard original.contains(where: \.isNewline) else { return false }
        return selected.filter { !$0.isWhitespace } == original.filter { !$0.isWhitespace }
    }

    /// True unless the text at the uncorrected position would also read as `original`.
    private func isUnambiguous(_ original: String, _ range: NSRange, _ offset: Int, _ text: String) -> Bool {
        let ns = text as NSString
        let others = [range.location + offset, range.location - offset].filter { $0 != range.location }
        return !others.contains {
            $0 >= 0 && $0 + range.length <= ns.length
                && ns.substring(with: NSRange(location: $0, length: range.length)) == original
        }
    }

    private func restore(_ caret: NSRange?, offset: Int, replaced range: NSRange, newLength: Int, element: AXElement) {
        guard let caret, caret.length == 0 else { return }
        let start = range.location + offset
        let delta = newLength - range.length
        if caret.location >= start + range.length {
            element.select(NSRange(location: caret.location + delta, length: 0))
        } else if caret.location <= start {
            element.select(caret)
        }
    }

    // MARK: - Waiting

    private func waitForChange(_ element: AXElement, from before: String, timeout: Double) async {
        let deadline = ContinuousClock.now + .seconds(timeout)
        while ContinuousClock.now < deadline, element.string(kAXValueAttribute) == before {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Long text arrives in several chunks: wait for the last one.
    private func settle(_ element: AXElement, expected: String) async {
        for _ in 0..<25 {
            if let value = element.string(kAXValueAttribute), Self.matches(value, expected) { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Equal apart from differences editors introduce on their own.
    private static func matches(_ a: String, _ b: String) -> Bool {
        func normalize(_ s: String) -> String {
            // Slack and others turn straight quotes into curly ones as text comes in.
            s.replacingOccurrences(of: "\u{00A0}", with: " ")
                .replacingOccurrences(of: "[’‘]", with: "'", options: .regularExpression)
                .replacingOccurrences(of: "[“”]", with: "\"", options: .regularExpression)
                .components(separatedBy: .newlines).filter { !$0.isEmpty }.joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return normalize(a) == normalize(b)
    }

    // MARK: - Synthetic input

    private func type(_ text: String, pid: pid_t) {
        for chunk in TextChunks.split(text) {
            let units = Array(chunk.utf16)
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: 0, keyDown: down) else { return }
                event.flags = []
                event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                event.postToPid(pid)
            }
        }
    }

    private func press(_ key: CGKeyCode, flags: CGEventFlags = [], pid: pid_t) {
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: key, keyDown: down) else { return }
            event.flags = flags
            event.postToPid(pid)
        }
    }

    /// Borrows the clipboard and gives back everything that was on it, images and files included.
    private func paste(_ text: String, pid: pid_t, until done: () async -> Void) async {
        let pasteboard = NSPasteboard.general
        let saved = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        // Tells clipboard managers not to record this.
        pasteboard.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
        let ours = pasteboard.changeCount

        press(9, flags: .maskCommand, pid: pid)
        await done()

        // The user copied something meanwhile: leave it.
        guard pasteboard.changeCount == ours else { return }
        pasteboard.clearContents()
        pasteboard.writeObjects(saved.map { contents in
            let item = NSPasteboardItem()
            for (type, data) in contents { item.setData(data, forType: type) }
            return item
        })
    }
}
