import AppKit
import QuillCore
import SwiftUI

/// The round button in the corner of the field.
struct WidgetView: View {
    let assistant: WritingAssistant
    let onPress: () -> Void

    var body: some View {
        ZStack {
            Circle().fill(.regularMaterial)
            Circle().fill(color.opacity(count > 0 ? 1 : 0.15))
            if count > 0 {
                Text(count > 99 ? "99+" : "\(count)")
                    .font(.system(size: count > 99 ? 9 : 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
            } else {
                Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(color)
            }
            if assistant.activity == .checking {
                ProgressRing(color: color)
            }
        }
        .frame(width: OverlayMetrics.widget, height: OverlayMetrics.widget)
        .overlay(Circle().strokeBorder(.primary.opacity(0.12)))
        .animation(.snappy(duration: 0.2), value: count)
        .accessibilityElement()
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(count == 0 ? "Quill, no issues" : "Quill, \(count) suggestion\(count == 1 ? "" : "s")")
        .accessibilityAction(.default, onPress)
    }

    private var count: Int { assistant.suggestions.count }

    private var color: Color {
        if assistant.suggestions.contains(where: \.category.isCorrectness) { return .red }
        if count > 0 { return .blue }
        return assistant.activity == .limited ? .orange : .green
    }

    private var symbol: String {
        switch assistant.activity {
        case .checking: "ellipsis"
        case .limited: "exclamationmark"
        case .idle: "checkmark"
        }
    }
}

private struct ProgressRing: View {
    let color: Color
    @State private var angle = 0.0

    var body: some View {
        Circle().trim(from: 0, to: 0.3).stroke(color, style: .init(lineWidth: 2, lineCap: .round))
            .rotationEffect(.degrees(angle))
            .onAppear { withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { angle = 360 } }
    }
}

/// Hosts the widget and tells a click from a drag.
final class WidgetHostView: NSHostingView<WidgetView> {
    var onClick: (() -> Void)?
    var onMoved: (() -> Void)?
    private var grab: NSPoint?
    private var dragged = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func mouseDown(with event: NSEvent) {
        grab = event.locationInWindow
        dragged = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let grab else { return }
        let point = event.locationInWindow
        guard dragged || hypot(point.x - grab.x, point.y - grab.y) > 3 else { return }
        dragged = true
        let mouse = NSEvent.mouseLocation
        window.setFrameOrigin(NSPoint(x: mouse.x - grab.x, y: mouse.y - grab.y))
    }

    override func mouseUp(with event: NSEvent) {
        if dragged { onMoved?() } else { onClick?() }
        grab = nil
    }
}
