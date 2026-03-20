import AppKit
import SwiftUI

@MainActor
final class FloatingPanelController {
    private let panel: FloatingPanel
    private let viewModel: CorrectionPanelViewModel

    var isVisible: Bool { panel.isVisible }

    init(viewModel: CorrectionPanelViewModel) {
        self.viewModel = viewModel

        let screenRect = NSScreen.main?.visibleFrame ?? .zero
        let panelRect = NSRect(
            x: screenRect.maxX - 360,
            y: screenRect.minY + 20,
            width: 340,
            height: 420
        )

        self.panel = FloatingPanel(contentRect: panelRect)

        let hostingView = NSHostingView(
            rootView: CorrectionPanelView(viewModel: viewModel)
        )
        panel.contentView = hostingView
    }

    func show() {
        panel.orderFront(nil)
    }

    func hide() {
        panel.orderOut(nil)
    }

    func toggle() {
        if panel.isVisible {
            hide()
        } else {
            show()
        }
    }
}
