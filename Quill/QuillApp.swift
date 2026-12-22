import KeyboardShortcuts
import SwiftData
import SwiftUI

@main
struct QuillApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(state: delegate.state)
        } label: {
            Image(systemName: delegate.state.settings.isEnabled && !delegate.state.settings.isPaused ? "pencil.and.outline" : "pencil.slash")
                .accessibilityLabel("Quill")
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let state = AppState()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Diagnostics.log.write(
            .info, "App", "Quill \(Diagnostics.version) started on macOS \(ProcessInfo.processInfo.operatingSystemVersionString), "
                + "accessibility \(AXIsProcessTrusted() ? "granted" : "missing"), model: \(state.assistant.model.status.summary)"
        )
        Task {
            await Diagnostics.recordNewCrashes()
            // macOS can take a while to write the report of the crash that led to this launch.
            try? await Task.sleep(for: .seconds(60))
            await Diagnostics.recordNewCrashes()
        }
        KeyboardShortcuts.onKeyUp(for: .togglePanel) { [state] in state.assistant.overlay.toggleAssistant() }
        TestHooks.listen(state)
        if AXIsProcessTrusted() {
            state.assistant.start()
        } else {
            state.showOnboarding()
            // Start as soon as access is granted, even if the welcome window was closed.
            Task {
                while !AXIsProcessTrusted() { try? await Task.sleep(for: .seconds(2)) }
                state.assistant.start()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Diagnostics.log.write(.info, "App", "Quit")
    }
}

@MainActor
final class AppState {
    let settings = SettingsStore()
    let history = HistoryStore()
    let assistant: WritingAssistant
    private var windows: [String: NSWindow] = [:]

    init() {
        assistant = WritingAssistant(settings: settings, history: history)
    }

    func showHistory() {
        show("Writing History", size: NSSize(width: 800, height: 600)) {
            HistoryContainerView().modelContainer(history.container)
        }
    }

    func showSettings() {
        show("Quill Settings", size: NSSize(width: 520, height: 460)) { SettingsView(settings: settings) }
    }

    func showOnboarding() {
        show("Welcome to Quill", size: NSSize(width: 500, height: 420)) {
            OnboardingView(assistant: assistant) { [weak self] in
                self?.assistant.start()
                self?.windows["Welcome to Quill"]?.close()
            }
        }
    }

    private func show(_ title: String, size: NSSize, @ViewBuilder content: () -> some View) {
        if windows[title]?.isVisible != true {
            let window = NSWindow(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
            )
            window.title = title
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: content())
            window.center()
            windows[title] = window
        }
        NSApp.activate()
        windows[title]?.makeKeyAndOrderFront(nil)
    }
}
