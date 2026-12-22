import AppKit
import SwiftUI

/// Borderless panel that floats over other apps and never takes the focus away from them.
final class OverlayPanel: NSPanel {
    private let acceptsKey: Bool

    init(clickThrough: Bool = false, acceptsKey: Bool = false) {
        self.acceptsKey = acceptsKey
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
        ignoresMouseEvents = clickThrough
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
    }

    override var canBecomeKey: Bool { acceptsKey }
    override var canBecomeMain: Bool { false }

    func reveal() {
        guard !isVisible || alphaValue < 1 else { return }
        if !isVisible { alphaValue = 0 }
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; animator().alphaValue = 1 }
    }

    func conceal() {
        guard isVisible else { return }
        alphaValue = 0
        orderOut(nil)
    }

    /// Shows SwiftUI content at its natural size.
    @discardableResult
    func host(_ view: some View) -> NSSize {
        let hosting = FirstClickHostingView(rootView: AnyView(view))
        hosting.sizingOptions = [.intrinsicContentSize]
        contentView = hosting
        let size = hosting.fittingSize
        setContentSize(size)
        return size
    }
}

/// Reacts to the first click even though Quill is never the active app.
private final class FirstClickHostingView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
