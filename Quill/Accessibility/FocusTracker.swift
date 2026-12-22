import AppKit
import ApplicationServices

/// Reports when the text, focus or position of the frontmost app's field may have changed.
@MainActor
final class FocusTracker {
    enum Event { case appChanged, content, moved, scrolled }

    var onEvent: ((Event) -> Void)?
    /// Something could not be followed in the current app.
    var onProblem: ((String) -> Void)?
    private(set) var app: NSRunningApplication?

    private let worker: AXWorker
    private var observer: AXObserver?
    private var observedField: AXElement?
    private var monitors: [Any] = []
    private var activation: NSObjectProtocol?

    init(worker: AXWorker) { self.worker = worker }

    func start() {
        stop()
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.attach(to: app) }
        }
        // Backup for apps that send no value-changed notification.
        add(.keyUp) { .content }
        add(.leftMouseUp) { .content }
        add(.scrollWheel) { .scrolled }
        attach(to: TestHooks.targetApp ?? NSWorkspace.shared.frontmostApplication)
    }

    func stop() {
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        activation = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        detach()
        app = nil
    }

    private func add(_ mask: NSEvent.EventTypeMask, _ event: @escaping @MainActor () -> Event) {
        let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            MainActor.assumeIsolated { self?.onEvent?(event()) }
        }
        if let monitor { monitors.append(monitor) }
    }

    // MARK: - Observing one app

    private func attach(to newApp: NSRunningApplication?) {
        if let target = TestHooks.targetApp, newApp?.processIdentifier != target.processIdentifier { return }
        // Only Quill's settings and history windows activate it; the floating panels never do.
        let newApp = newApp?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : newApp
        guard newApp?.processIdentifier != app?.processIdentifier || newApp == nil else { return }
        detach()
        app = newApp
        guard let pid = newApp?.processIdentifier, pid > 0 else { onEvent?(.appChanged); return }

        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, name, context in
            guard let context else { return }
            let tracker = Unmanaged<FocusTracker>.fromOpaque(context).takeUnretainedValue()
            let name = name as String
            MainActor.assumeIsolated { tracker.received(name) }
        }
        let status = AXObserverCreate(pid, callback, &created)
        if status != .success { onProblem?("cannot observe the app (AXError \(status.rawValue))") }
        if status == .success, let created {
            observer = created
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
            let element = AXElement.application(pid)
            for name in [
                kAXFocusedUIElementChangedNotification, kAXFocusedWindowChangedNotification,
                kAXWindowMovedNotification, kAXWindowResizedNotification, kAXWindowMiniaturizedNotification
            ] { observe(name, on: element) }
        }
        Task { [worker] in
            await worker.wake(pid: pid)
            onEvent?(.appChanged)
        }
    }

    private func detach() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        observedField = nil
    }

    /// Follows edits in the given field.
    func watch(_ field: AXElement?) {
        guard field != observedField else { return }
        if let observer, let observedField {
            for name in [kAXValueChangedNotification, kAXSelectedTextChangedNotification] {
                AXObserverRemoveNotification(observer, observedField.raw, name as CFString)
            }
        }
        observedField = field
        guard let field else { return }
        for name in [kAXValueChangedNotification, kAXSelectedTextChangedNotification] { observe(name, on: field) }
    }

    private func observe(_ name: String, on element: AXElement) {
        guard let observer else { return }
        let status = AXObserverAddNotification(observer, element.raw, name as CFString, Unmanaged.passUnretained(self).toOpaque())
        if status != .success, status != .notificationAlreadyRegistered {
            onProblem?("cannot observe \(name) (AXError \(status.rawValue))")
        }
    }

    private func received(_ name: String) {
        switch name {
        case kAXWindowMovedNotification, kAXWindowResizedNotification, kAXWindowMiniaturizedNotification: onEvent?(.moved)
        default: onEvent?(.content)
        }
    }
}
