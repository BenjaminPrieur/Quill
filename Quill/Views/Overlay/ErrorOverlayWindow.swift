import AppKit

final class ErrorOverlayWindow: NSWindow {
    init() {
        // Full screen overlay
        let screenFrame = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)

        super.init(
            contentRect: screenFrame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )

        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        level = .statusBar
        ignoresMouseEvents = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isReleasedWhenClosed = false
    }

    // Allow the overlay view to handle hit testing
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
