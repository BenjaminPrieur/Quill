import AppKit
import SwiftUI

struct ErrorHighlight {
    let rect: CGRect
    let correction: CorrectionResult
}

final class ErrorOverlayView: NSView {
    var highlights: [ErrorHighlight] = [] {
        didSet {
            needsDisplay = true
            updateTrackingAreas()
        }
    }

    var onErrorHovered: ((ErrorHighlight, NSRect) -> Void)?
    var onHoverExited: (() -> Void)?

    private let hitPadding: CGFloat = 6
    private let waveAmplitude: CGFloat = 2
    private let waveLength: CGFloat = 6
    private var errorTrackingAreas: [NSTrackingArea] = []
    private var currentHoveredIndex: Int?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(dirtyRect)

        for highlight in highlights {
            drawWavyUnderline(in: ctx, for: highlight)
        }
    }

    private func drawWavyUnderline(in ctx: CGContext, for highlight: ErrorHighlight) {
        let rect = highlight.rect
        let color: NSColor = switch highlight.correction.category {
        case .grammar: .systemRed
        case .spelling: .systemRed
        case .style: .systemBlue
        case .wordChoice: .systemPurple
        case .rephrase: .systemGreen
        }

        let y = rect.minY - 2
        let startX = rect.minX
        let endX = rect.maxX

        let path = NSBezierPath()
        path.move(to: NSPoint(x: startX, y: y))

        var x = startX
        while x < endX {
            let nextX = min(x + waveLength / 2, endX)
            let isUp = Int((x - startX) / (waveLength / 2)) % 2 == 0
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

    // MARK: - Hit Testing (pass-through except on error regions)

    override func hitTest(_ point: NSPoint) -> NSView? {
        let localPoint = convert(point, from: superview)
        for highlight in highlights {
            let hitRect = highlight.rect.insetBy(dx: -hitPadding, dy: -hitPadding)
            if hitRect.contains(localPoint) {
                return self
            }
        }
        return nil
    }

    // MARK: - Tracking Areas for Hover

    override func updateTrackingAreas() {
        // Remove old tracking areas
        for area in errorTrackingAreas {
            removeTrackingArea(area)
        }
        errorTrackingAreas.removeAll()

        // Add one per highlight
        for (index, highlight) in highlights.enumerated() {
            let trackingRect = highlight.rect.insetBy(dx: -hitPadding, dy: -hitPadding)
            let area = NSTrackingArea(
                rect: trackingRect,
                options: [.mouseEnteredAndExited, .activeAlways],
                owner: self,
                userInfo: ["index": index]
            )
            addTrackingArea(area)
            errorTrackingAreas.append(area)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        guard let index = event.trackingArea?.userInfo?["index"] as? Int,
              index < highlights.count else { return }

        currentHoveredIndex = index
        let highlight = highlights[index]
        onErrorHovered?(highlight, highlight.rect)
    }

    override func mouseExited(with event: NSEvent) {
        // Small delay to allow moving mouse to the popover window
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.onHoverExited?()
        }
        currentHoveredIndex = nil
    }
}
