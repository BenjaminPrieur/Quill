import AppKit
import QuillCore
import SwiftUI

/// Owns everything Quill draws over other apps.
@MainActor
final class OverlayController {
    private unowned let assistant: WritingAssistant

    private let marksPanel = OverlayPanel(clickThrough: true)
    private let underlines = UnderlineView()
    private let cardPanel = OverlayPanel()
    private let widgetPanel = OverlayPanel()
    private let assistantPanel = OverlayPanel(acceptsKey: true)

    private var field: FieldSnapshot?
    private var marks: [OverlayMark] = []
    private var hovered: String?
    private var hoverTask: Task<Void, Never>?
    private var monitors: [Any] = []

    var isAssistantOpen: Bool { assistantPanel.isVisible }

    init(assistant: WritingAssistant) {
        self.assistant = assistant
        marksPanel.contentView = underlines
        let widget = WidgetHostView(rootView: WidgetView(assistant: assistant) { [weak assistant] in
            assistant?.overlay.toggleAssistant()
        })
        widget.onClick = { [weak self] in self?.toggleAssistant() }
        widget.onMoved = { [weak self] in self?.saveWidgetPosition() }
        widgetPanel.contentView = widget
        widgetPanel.setContentSize(NSSize(width: OverlayMetrics.widget, height: OverlayMetrics.widget))
    }

    /// Shows the card of the nth suggestion, for tests.
    func hover(_ index: Int) {
        if marks.indices.contains(index) { showCard(for: marks[index]) }
    }

    // MARK: - Updating

    func prepare(for field: FieldSnapshot) {
        self.field = field
        startTrackingMouse()
    }

    func show(_ marks: [OverlayMark], in field: FieldSnapshot) {
        self.marks = marks
        self.field = field
        let area = ScreenSpace.toAppKit(field.visibleFrame).insetBy(dx: -4, dy: -4)
        let lines = marks.flatMap { mark in
            mark.rects.map { rect -> UnderlineView.Line in
                let screen = ScreenSpace.toAppKit(rect)
                return .init(id: mark.suggestion.id, rect: screen.offsetBy(dx: -area.minX, dy: -area.minY), category: mark.suggestion.category)
            }
        }
        if lines.isEmpty {
            marksPanel.conceal()
        } else {
            if marksPanel.frame != area { marksPanel.setFrame(area, display: false) }
            underlines.lines = lines
            marksPanel.reveal()
        }
        if let hovered, !marks.contains(where: { $0.suggestion.id == hovered }) { hideCard() }
        updateWidget()
        TestHooks.report(marks)
    }

    /// Hides what is attached to text positions while they are changing.
    func hideMarks() {
        marksPanel.conceal()
        hideCard()
    }

    func hideAll() {
        hideMarks()
        widgetPanel.conceal()
        closeAssistant()
        stopTrackingMouse()
        marks = []
        field = nil
    }

    func updateWidget() {
        guard let field, field.text.contains(where: { $0.isLetter }), field.visibleFrame.width > 0,
              !assistant.suggestions.isEmpty || assistant.settings.showsWidgetWhenClean else {
            widgetPanel.conceal()
            return
        }
        let origin = widgetOrigin(for: field)
        if widgetPanel.frame.origin != origin { widgetPanel.setFrameOrigin(origin) }
        widgetPanel.reveal()
    }

    // MARK: - Widget position

    private func widgetAnchor(for field: FieldSnapshot) -> NSPoint {
        let area = ScreenSpace.toAppKit(field.visibleFrame)
        let size = OverlayMetrics.widget
        let y = area.height < size + 16 ? area.midY - size / 2 : area.minY + 8
        return NSPoint(x: area.maxX - size - 10, y: y)
    }

    private func widgetOrigin(for field: FieldSnapshot) -> NSPoint {
        var origin = widgetAnchor(for: field)
        if let id = assistant.bundleID, let offset = assistant.settings.widgetOffsets[id], offset.count == 2 {
            origin.x += offset[0]
            origin.y += offset[1]
        }
        let frame = NSRect(origin: origin, size: widgetPanel.frame.size)
        return clamp(frame, near: ScreenSpace.toAppKit(field.visibleFrame)).origin
    }

    private func saveWidgetPosition() {
        guard let field, let id = assistant.bundleID else { return }
        let anchor = widgetAnchor(for: field)
        assistant.settings.widgetOffsets[id] = [widgetPanel.frame.minX - anchor.x, widgetPanel.frame.minY - anchor.y]
    }

    // MARK: - Hovering

    private func startTrackingMouse() {
        guard monitors.isEmpty else { return }
        let moved = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseMoved() }
        }
        let movedInside = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .mouseEntered, .mouseExited]) { [weak self] event in
            MainActor.assumeIsolated { self?.mouseMoved() }
            return event
        }
        let clicked = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.hideCard() }
        }
        monitors = [moved, movedInside, clicked].compactMap { $0 }
    }

    private func stopTrackingMouse() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    private func mouseMoved() {
        let mouse = NSEvent.mouseLocation
        if cardPanel.isVisible, cardPanel.frame.insetBy(dx: 8, dy: 4).contains(mouse) {
            hoverTask?.cancel()
            hoverTask = nil
            return
        }
        let isOverAssistant = isAssistantOpen && assistantPanel.frame.contains(mouse)
        let target = isOverAssistant ? nil : mark(at: mouse)
        guard target?.suggestion.id != hovered || hoverTask != nil else { return }
        hoverTask?.cancel()
        hoverTask = nil
        guard target?.suggestion.id != hovered else { return }
        hoverTask = Task {
            try? await Task.sleep(for: .milliseconds(target == nil ? 280 : 90))
            guard !Task.isCancelled else { return }
            hoverTask = nil
            if let target { showCard(for: target) } else { hideCard() }
        }
    }

    private func mark(at point: NSPoint) -> OverlayMark? {
        guard marksPanel.isVisible else { return nil }
        return marks.first { $0.rects.contains { ScreenSpace.toAppKit($0).insetBy(dx: -2, dy: -4).contains(point) } }
    }

    // MARK: - Card

    func showCard(for mark: OverlayMark) {
        let suggestion = mark.suggestion
        let mouse = NSEvent.mouseLocation
        let rects = mark.rects.map(ScreenSpace.toAppKit)
        guard let anchor = rects.first(where: { $0.insetBy(dx: -4, dy: -6).contains(mouse) }) ?? rects.first else { return }
        hovered = suggestion.id
        underlines.highlighted = suggestion.id

        let size = cardPanel.host(SuggestionCard(
            suggestion: suggestion,
            onAccept: { [weak self] replacement in
                self?.hideCard()
                Task { await self?.assistant.accept(suggestion, replacement: replacement) }
            },
            onDismiss: { [weak self] in self?.hideCard(); self?.assistant.dismiss(suggestion) },
            onLearn: { [weak self] in self?.hideCard(); self?.assistant.addToDictionary(suggestion) }
        ))
        place(cardPanel, size: size, by: anchor, alignRight: false, gap: 4)
    }

    private func hideCard() {
        hoverTask?.cancel()
        hoverTask = nil
        hovered = nil
        underlines.highlighted = nil
        cardPanel.conceal()
    }

    // MARK: - Assistant panel

    func toggleAssistant() {
        if isAssistantOpen { closeAssistant() } else { openAssistant() }
    }

    func openAssistant() {
        guard field != nil else { return }
        hideCard()
        let size = assistantPanel.host(AssistantView(assistant: assistant) { [weak self] in self?.closeAssistant() })
        place(assistantPanel, size: size, by: widgetPanel.frame, alignRight: true, gap: 6)
    }

    func closeAssistant() {
        assistantPanel.conceal()
        assistantPanel.contentView = nil
    }

    // MARK: - Placement

    /// Below the anchor when there is room, above it otherwise.
    private func place(_ panel: OverlayPanel, size: NSSize, by anchor: NSRect, alignRight: Bool, gap: CGFloat) {
        let shadow = OverlayMetrics.shadow
        let screen = ScreenSpace.screen(containing: anchor)?.visibleFrame ?? anchor
        let x = alignRight ? anchor.maxX - size.width + shadow : anchor.minX - shadow
        let below = anchor.minY - gap - size.height + shadow
        let y = below + shadow >= screen.minY ? below : anchor.maxY + gap - shadow
        let frame = clamp(NSRect(origin: NSPoint(x: x, y: y), size: size), near: anchor)
        panel.setFrame(frame, display: true)
        panel.reveal()
    }

    private func clamp(_ frame: NSRect, near anchor: NSRect) -> NSRect {
        guard let area = ScreenSpace.screen(containing: anchor)?.visibleFrame else { return frame }
        var result = frame
        result.origin.x = min(max(frame.minX, area.minX), max(area.minX, area.maxX - frame.width))
        result.origin.y = min(max(frame.minY, area.minY), max(area.minY, area.maxY - frame.height))
        return result
    }
}
