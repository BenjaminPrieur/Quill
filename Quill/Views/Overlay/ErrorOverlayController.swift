import AppKit
import ApplicationServices
import SwiftUI

@MainActor
final class ErrorOverlayController: NSObject {
    /// One small window per error underline, positioned directly at the text
    private var underlineWindows: [NSWindow] = []
    private var correctionWindow: NSWindow?
    private var badgeWindow: NSWindow?
    private var appSwitchObserver: NSObjectProtocol?
    private var isMouseInCorrectionWindow = false
    private var currentSnapshot: TextElementSnapshot?
    private var currentCorrections: [CorrectionResult] = []
    /// Screen rects for each correction (parallel to currentCorrections)
    private var correctionRects: [Int: NSRect] = [:]
    private var correctionRanges: [Int: CFRange] = [:]
    private var indicatorBarWindow: NSWindow?

    override init() {
        super.init()

        appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               app.bundleIdentifier == Bundle.main.bundleIdentifier {
                return
            }
            Task { @MainActor in
                self?.clearHighlights()
            }
        }
    }

    func removeObservers() {
        if let observer = appSwitchObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            appSwitchObserver = nil
        }
    }

    // MARK: - Public API

    func updateHighlights(
        corrections: [CorrectionResult],
        snapshot: TextElementSnapshot?,
        accessibilityService: AccessibilityService
    ) {
        clearHighlights()
        currentSnapshot = snapshot
        currentCorrections = corrections

        qlog("[Overlay] updateHighlights: \(corrections.count) corrections, snapshot=\(snapshot != nil), boundsSupported=\(snapshot?.supportsBoundsForRange ?? false)")

        guard let snapshot else {
            qlog("[Overlay] No snapshot, showing badge only")
            return
        }

        // Try to create individual underline windows at each error
        var createdUnderlines = 0
        if snapshot.supportsBoundsForRange {
            for (index, correction) in corrections.enumerated() {
                guard let cfRange = accessibilityService.findSubstringRange(
                    substring: correction.original,
                    in: snapshot
                ) else { continue }

                guard let screenRect = accessibilityService.boundsForTextRange(
                    location: cfRange.location,
                    length: cfRange.length,
                    in: snapshot
                ) else { continue }

                qlog("[Overlay] underline for '\(correction.original)' at \(screenRect)")
                correctionRects[index] = screenRect
                correctionRanges[index] = cfRange
                createUnderlineWindow(at: screenRect, index: index, category: correction.category)
                createdUnderlines += 1
            }
        }

        // If no per-word underlines could be created, show indicator bar at text field edge
        if createdUnderlines == 0, let frame = snapshot.elementFrame {
            qlog("[Overlay] No per-word underlines, showing indicator bar")
            showIndicatorBar(corrections: corrections, near: frame)
        }

        // Always show badge near the text field
        if let frame = snapshot.elementFrame {
            showErrorBadge(corrections: corrections, near: frame)
        }
    }

    func showTestHighlight() {
        guard let screen = NSScreen.main else { return }
        let testRect = NSRect(
            x: screen.frame.midX - 50,
            y: screen.frame.midY,
            width: 100,
            height: 18
        )
        currentCorrections = [CorrectionResult(
            original: "test",
            corrected: "Test",
            explanation: "Test highlight to verify rendering.",
            category: .spelling
        )]
        correctionRects[0] = testRect
        correctionRanges[0] = CFRange(location: 0, length: 4)
        createUnderlineWindow(at: testRect, index: 0, category: .spelling)
    }

    func clearHighlights() {
        for window in underlineWindows {
            window.orderOut(nil)
        }
        underlineWindows.removeAll()
        indicatorBarWindow?.orderOut(nil)
        indicatorBarWindow = nil
        hideCorrectionWindow()
        hideBadge()
        currentSnapshot = nil
        currentCorrections = []
        correctionRects = [:]
        correctionRanges = [:]
    }

    // MARK: - Underline Windows (one per error)

    private func createUnderlineWindow(at screenRect: NSRect, index: Int, category: ErrorCategory) {
        let underlineHeight: CGFloat = 6
        let windowFrame = NSRect(
            x: screenRect.origin.x,
            y: screenRect.origin.y - underlineHeight,
            width: screenRect.width,
            height: underlineHeight
        )

        let underlineView = WavyUnderlineView(
            frame: NSRect(origin: .zero, size: windowFrame.size),
            category: category
        )

        let window = NSWindow(
            contentRect: windowFrame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.level = .statusBar
        window.contentView = underlineView
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = false

        // Tracking area for hover — use index to look up correction later
        let trackingArea = NSTrackingArea(
            rect: underlineView.bounds.insetBy(dx: -4, dy: -8),
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: ["index": index]
        )
        underlineView.addTrackingArea(trackingArea)

        window.orderFrontRegardless()
        underlineWindows.append(window)
    }

    // MARK: - Indicator Bar (fallback when per-word underlines unavailable)

    private func showIndicatorBar(corrections: [CorrectionResult], near elementFrame: CGRect) {
        indicatorBarWindow?.orderOut(nil)

        let barHeight: CGFloat = 3
        let hasErrors = corrections.contains { $0.category == .grammar || $0.category == .spelling }
        let hasRephrase = corrections.contains { $0.category == .rephrase }
        let barColor: NSColor = hasErrors ? .systemRed : (hasRephrase ? .systemGreen : .systemBlue)

        // Estimate text width from snapshot — use average char width (~7pt for system font)
        let textLength = currentSnapshot?.fullText.count ?? 0
        let estimatedTextWidth = min(CGFloat(textLength) * 7.0, elementFrame.width)
        let barWidth = max(estimatedTextWidth, 40) // minimum 40pt

        let barFrame = NSRect(
            x: elementFrame.origin.x,
            y: elementFrame.origin.y - barHeight,
            width: barWidth,
            height: barHeight
        )

        let barView = NSView(frame: NSRect(origin: .zero, size: barFrame.size))
        barView.wantsLayer = true
        barView.layer?.backgroundColor = barColor.withAlphaComponent(0.7).cgColor

        let window = NSWindow(
            contentRect: clampToScreen(barFrame),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.level = .statusBar
        window.contentView = barView
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.orderFrontRegardless()

        indicatorBarWindow = window
    }

    // MARK: - Error Badge

    private func showErrorBadge(corrections: [CorrectionResult], near elementFrame: CGRect) {
        hideBadge()

        let badgeView = ErrorBadgeView(
            count: corrections.count,
            corrections: corrections,
            onTap: { [weak self] in
                guard let self else { return }
                self.showCorrectionsPopover(
                    corrections: corrections,
                    near: elementFrame
                )
            }
        )

        let hostingView = NSHostingView(rootView: badgeView)
        hostingView.setFrameSize(hostingView.fittingSize)

        let badgeSize = hostingView.fittingSize
        let badgeFrame = NSRect(
            x: elementFrame.maxX - badgeSize.width - 8,
            y: elementFrame.origin.y - badgeSize.height - 4,
            width: badgeSize.width,
            height: badgeSize.height
        )

        let window = NSWindow(
            contentRect: clampToScreen(badgeFrame),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.level = .statusBar
        window.contentView = hostingView
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = false
        window.orderFrontRegardless()

        badgeWindow = window
    }

    private func hideBadge() {
        badgeWindow?.orderOut(nil)
        badgeWindow = nil
    }

    // MARK: - Corrections Popover (badge click)

    private func showCorrectionsPopover(corrections: [CorrectionResult], near elementFrame: CGRect) {
        hideCorrectionWindow()

        let popoverView = CorrectionsListPopoverView(
            corrections: corrections,
            onApplyFix: { [weak self] correction in
                self?.applyFix(correction)
            },
            onDismiss: { [weak self] in
                self?.hideCorrectionWindow()
            }
        )

        let hostingView = NSHostingView(rootView: popoverView)
        hostingView.setFrameSize(hostingView.fittingSize)

        let size = hostingView.fittingSize
        let spacing: CGFloat = 8
        let spaceBelow = elementFrame.origin.y

        let tentative: NSRect
        if spaceBelow >= size.height + spacing {
            tentative = NSRect(
                x: elementFrame.maxX - size.width,
                y: elementFrame.origin.y - size.height - spacing,
                width: size.width,
                height: size.height
            )
        } else {
            tentative = NSRect(
                x: elementFrame.maxX - size.width,
                y: elementFrame.maxY + spacing,
                width: size.width,
                height: size.height
            )
        }

        showPopoverWindow(hostingView: hostingView, frame: clampToScreen(tentative))
    }

    // MARK: - Inline Hover Popover

    private func showInlineCorrectionPopover(correction: CorrectionResult, near screenRect: NSRect, cfRange: CFRange) {
        hideCorrectionWindow()

        let popoverView = ErrorPopoverView(
            correction: correction,
            onApplyFix: { [weak self] in
                self?.applyFix(correction)
            },
            onDismiss: { [weak self] in
                self?.hideCorrectionWindow()
            }
        )

        let hostingView = NSHostingView(rootView: popoverView)
        hostingView.setFrameSize(hostingView.fittingSize)

        let size = hostingView.fittingSize
        let spacing: CGFloat = 8
        let spaceBelow = screenRect.origin.y

        let tentative: NSRect
        if spaceBelow >= size.height + spacing {
            tentative = NSRect(
                x: screenRect.origin.x,
                y: screenRect.origin.y - size.height - spacing,
                width: size.width,
                height: size.height
            )
        } else {
            tentative = NSRect(
                x: screenRect.origin.x,
                y: screenRect.maxY + spacing,
                width: size.width,
                height: size.height
            )
        }

        showPopoverWindow(hostingView: hostingView, frame: clampToScreen(tentative))
    }

    private func showPopoverWindow(hostingView: NSHostingView<some View>, frame: NSRect) {
        let window = NSWindow(
            contentRect: frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.level = .statusBar
        window.contentView = hostingView
        window.isReleasedWhenClosed = false

        let trackingArea = NSTrackingArea(
            rect: hostingView.bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: ["popover": true]
        )
        hostingView.addTrackingArea(trackingArea)

        window.orderFrontRegardless()
        correctionWindow = window
    }

    // MARK: - Apply Fix

    private func applyFix(_ correction: CorrectionResult) {
        guard let snapshot = currentSnapshot else {
            copyToClipboard(correction.corrected)
            hideCorrectionWindow()
            return
        }

        guard let range = snapshot.fullText.range(of: correction.original) else {
            copyToClipboard(correction.corrected)
            hideCorrectionWindow()
            return
        }

        let nsRange = NSRange(range, in: snapshot.fullText)
        let cfRange = CFRange(location: nsRange.location, length: nsRange.length)

        // Hide all overlay windows so they don't steal focus
        hideCorrectionWindow()
        for w in underlineWindows { w.orderOut(nil) }
        badgeWindow?.orderOut(nil)
        indicatorBarWindow?.orderOut(nil)

        // Re-activate the target app before modifying text
        activateTargetApp(for: snapshot.element)

        // Wait for the target app to regain focus and the text field to be active
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            self.performReplacement(
                snapshot: snapshot,
                correction: correction,
                cfRange: cfRange
            )
        }
    }

    private func performReplacement(snapshot: TextElementSnapshot, correction: CorrectionResult, cfRange: CFRange) {
        // Try AX attribute replacement first (native apps)
        var success = replaceTextInElement(
            snapshot.element,
            range: cfRange,
            replacement: correction.corrected
        )

        // Fallback: replace entire AXValue
        if !success {
            qlog("[Overlay] AX select+replace failed, trying full value replacement")
            success = replaceFullValue(
                in: snapshot,
                original: correction.original,
                replacement: correction.corrected
            )
        }

        if success {
            qlog("[Overlay] Applied fix: '\(correction.original)' → '\(correction.corrected)'")
            let updatedText = snapshot.fullText.replacingOccurrences(
                of: correction.original,
                with: correction.corrected
            )
            currentSnapshot = TextElementSnapshot(
                element: snapshot.element,
                fullText: updatedText,
                elementFrame: snapshot.elementFrame,
                supportsBoundsForRange: snapshot.supportsBoundsForRange
            )
        } else {
            qlog("[Overlay] All replacement methods failed, copying to clipboard")
            copyToClipboard(correction.corrected)
        }

        removeAppliedCorrection(correction)
    }

    /// Activate the app that owns the AX element so it receives keyboard events.
    private func activateTargetApp(for element: AXUIElement) {
        var pid: pid_t = 0
        let result = AXUIElementGetPid(element, &pid)
        guard result == .success else {
            qlog("[Overlay] activateTargetApp: failed to get PID")
            return
        }
        if let app = NSRunningApplication(processIdentifier: pid) {
            app.activate()
            qlog("[Overlay] activateTargetApp: activated PID \(pid) (\(app.localizedName ?? "?"))")
        }
    }

    private func copyToClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Replace by setting the entire AXValue — works for Electron apps (Slack, Discord)
    private func replaceFullValue(in snapshot: TextElementSnapshot, original: String, replacement: String) -> Bool {
        let newText = snapshot.fullText.replacingOccurrences(of: original, with: replacement)
        let result = AXUIElementSetAttributeValue(
            snapshot.element,
            kAXValueAttribute as CFString,
            newText as CFTypeRef
        )
        if result == .success {
            qlog("[Overlay] Full value replacement succeeded")
            return true
        }
        qlog("[Overlay] Full value replacement failed (\(result.rawValue))")
        return false
    }

    /// Remove one correction and refresh overlay. If none left, clear everything.
    private func removeAppliedCorrection(_ correction: CorrectionResult) {
        guard let index = currentCorrections.firstIndex(where: { $0.id == correction.id }) else {
            clearHighlights()
            return
        }

        // Remove the underline window for this correction
        if index < underlineWindows.count {
            underlineWindows[index].orderOut(nil)
            underlineWindows.remove(at: index)
        }
        currentCorrections.remove(at: index)
        correctionRects.removeValue(forKey: index)
        correctionRanges.removeValue(forKey: index)

        // Re-index remaining rects/ranges
        var newRects: [Int: NSRect] = [:]
        var newRanges: [Int: CFRange] = [:]
        for (i, _) in currentCorrections.enumerated() {
            // Find the old index for this correction (it shifted)
            let oldIndex = i >= index ? i + 1 : i
            if let rect = correctionRects[oldIndex] { newRects[i] = rect }
            if let range = correctionRanges[oldIndex] { newRanges[i] = range }
        }
        correctionRects = newRects
        correctionRanges = newRanges

        if currentCorrections.isEmpty {
            clearHighlights()
        } else {
            // Re-show remaining underline windows and badge
            for w in underlineWindows { w.orderFrontRegardless() }
            if let frame = currentSnapshot?.elementFrame {
                showErrorBadge(corrections: currentCorrections, near: frame)
            }
        }
    }

    private func replaceTextInElement(_ element: AXUIElement, range: CFRange, replacement: String) -> Bool {
        var axRange = range
        guard let rangeValue = AXValueCreate(.cfRange, &axRange) else { return false }

        // Step 1: Select the error text range
        let selectResult = AXUIElementSetAttributeValue(
            element,
            kAXSelectedTextRangeAttribute as CFString,
            rangeValue
        )
        guard selectResult == .success else {
            qlog("[Overlay] replaceText: select failed (\(selectResult.rawValue))")
            return false
        }

        qlog("[Overlay] replaceText: selected range \(range.location):\(range.length)")

        // Always use Cmd+V — AX attribute writes look successful but don't
        // actually update the UI in Electron apps (Slack, Claude, Discord).
        return pasteText(replacement)
    }

    /// Put text on clipboard and simulate Cmd+V to paste it.
    private func pasteText(_ text: String) -> Bool {
        // Save current clipboard
        let pasteboard = NSPasteboard.general
        let oldContents = pasteboard.string(forType: .string)

        // Set replacement text
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        // Simulate Cmd+V keydown + keyup
        let source = CGEventSource(stateID: .combinedSessionState)
        // 'v' keycode = 9
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false) else {
            qlog("[Overlay] pasteText: failed to create CGEvent")
            return false
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)

        // Restore old clipboard after a short delay
        if let oldContents {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                pasteboard.clearContents()
                pasteboard.setString(oldContents, forType: .string)
            }
        }

        qlog("[Overlay] pasteText: simulated Cmd+V")
        return true
    }

    // MARK: - Helpers

    private func hideCorrectionWindow() {
        correctionWindow?.orderOut(nil)
        correctionWindow = nil
        isMouseInCorrectionWindow = false
    }

    private func clampToScreen(_ frame: NSRect) -> NSRect {
        guard let screen = NSScreen.main else { return frame }
        var c = frame
        if c.maxX > screen.visibleFrame.maxX { c.origin.x = screen.visibleFrame.maxX - c.width }
        if c.origin.x < screen.visibleFrame.origin.x { c.origin.x = screen.visibleFrame.origin.x }
        if c.origin.y < screen.visibleFrame.origin.y { c.origin.y = screen.visibleFrame.origin.y }
        if c.maxY > screen.visibleFrame.maxY { c.origin.y = screen.visibleFrame.maxY - c.height }
        return c
    }

    // MARK: - Mouse Tracking

    @objc nonisolated func mouseEntered(with event: NSEvent) {
        let isPopover = event.trackingArea?.userInfo?["popover"] != nil
        let index = event.trackingArea?.userInfo?["index"] as? Int
        Task { @MainActor in
            if isPopover {
                self.isMouseInCorrectionWindow = true
            } else if let index,
                      index < self.currentCorrections.count,
                      let screenRect = self.correctionRects[index] {
                let correction = self.currentCorrections[index]
                let cfRange = self.correctionRanges[index] ?? CFRange(location: 0, length: 0)
                self.showInlineCorrectionPopover(
                    correction: correction,
                    near: screenRect,
                    cfRange: cfRange
                )
            }
        }
    }

    @objc nonisolated func mouseExited(with event: NSEvent) {
        let isPopover = event.trackingArea?.userInfo?["popover"] != nil
        Task { @MainActor in
            if isPopover {
                self.isMouseInCorrectionWindow = false
                try? await Task.sleep(for: .milliseconds(300))
                guard !self.isMouseInCorrectionWindow else { return }
                self.hideCorrectionWindow()
            } else {
                try? await Task.sleep(for: .milliseconds(400))
                guard !self.isMouseInCorrectionWindow else { return }
                self.hideCorrectionWindow()
            }
        }
    }
}

// MARK: - Wavy Underline View (drawn in each small window)

final class WavyUnderlineView: NSView {
    private let category: ErrorCategory
    private let waveAmplitude: CGFloat = 1.5
    private let waveLength: CGFloat = 5

    init(frame: NSRect, category: ErrorCategory) {
        self.category = category
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(dirtyRect)

        let color: NSColor = switch category {
        case .grammar: .systemRed
        case .spelling: .systemRed
        case .style: .systemBlue
        case .wordChoice: .systemPurple
        case .rephrase: .systemGreen
        }

        let y = bounds.midY
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 0, y: y))

        var x: CGFloat = 0
        while x < bounds.width {
            let nextX = min(x + waveLength / 2, bounds.width)
            let isUp = Int(x / (waveLength / 2)) % 2 == 0
            let controlY = y + (isUp ? waveAmplitude : -waveAmplitude)
            path.curve(
                to: NSPoint(x: nextX, y: y),
                controlPoint1: NSPoint(x: x + (nextX - x) * 0.5, y: controlY),
                controlPoint2: NSPoint(x: x + (nextX - x) * 0.5, y: controlY)
            )
            x = nextX
        }

        color.withAlphaComponent(0.85).setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }
}

// MARK: - Error Badge View

struct ErrorBadgeView: View {
    let count: Int
    let corrections: [CorrectionResult]
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 4) {
                Circle()
                    .fill(badgeColor)
                    .frame(width: 10, height: 10)
                Text("\(count)")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(badgeColor.opacity(0.9))
            .clipShape(Capsule())
            .shadow(color: .black.opacity(0.25), radius: 4, x: 0, y: 2)
        }
        .buttonStyle(.plain)
    }

    private var badgeColor: Color {
        corrections.contains { $0.category == .grammar || $0.category == .spelling } ? .red : .orange
    }
}

// MARK: - Corrections List Popover

struct CorrectionsListPopoverView: View {
    let corrections: [CorrectionResult]
    let onApplyFix: (CorrectionResult) -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("\(corrections.count) issue\(corrections.count == 1 ? "" : "s") found")
                    .font(.headline)
                Spacer()
                Button(action: onDismiss) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(corrections) { correction in
                        correctionRow(correction)
                        if correction.id != corrections.last?.id {
                            Divider().padding(.horizontal, 14)
                        }
                    }
                }
            }
            .frame(maxHeight: 300)

            Spacer().frame(height: 4)
        }
        .frame(width: 300)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .shadow(color: .black.opacity(0.2), radius: 12, x: 0, y: 4)
    }

    private func correctionRow(_ correction: CorrectionResult) -> some View {
        Button {
            onApplyFix(correction)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: correction.category.systemImage)
                        .font(.caption2)
                    Text(correction.category.displayName)
                        .font(.caption2.weight(.medium))
                }
                .foregroundStyle(correction.category.swiftUIColor)

                HStack(spacing: 6) {
                    Text(correction.original)
                        .strikethrough()
                        .foregroundStyle(.red.opacity(0.8))
                    Image(systemName: "arrow.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(correction.corrected)
                        .foregroundStyle(.tint)
                        .fontWeight(.semibold)
                }
                .font(.callout)

                if !correction.explanation.isEmpty {
                    Text(correction.explanation)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
    }
}
