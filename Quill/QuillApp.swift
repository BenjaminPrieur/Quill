import SwiftUI
import SwiftData
import KeyboardShortcuts

@MainActor
final class AppState: ObservableObject {
    let container: ModelContainer
    let ollamaService: OllamaService
    let accessibilityService: AccessibilityService
    let grammarCheckService: GrammarCheckService
    let overlayController: ErrorOverlayController
    var panelController: FloatingPanelController?
    private var historyWindow: NSWindow?

    init() {
        let container = try! ModelContainer(for: GrammarError.self)
        self.container = container

        let ollama = OllamaService()
        let accessibility = AccessibilityService()
        let overlay = ErrorOverlayController()
        let grammar = GrammarCheckService(
            accessibilityService: accessibility,
            ollamaService: ollama,
            modelContext: container.mainContext
        )
        grammar.overlayController = overlay

        self.ollamaService = ollama
        self.accessibilityService = accessibility
        self.grammarCheckService = grammar
        self.overlayController = overlay
    }

    func togglePanel() {
        if panelController == nil {
            let viewModel = CorrectionPanelViewModel(
                grammarCheckService: grammarCheckService,
                ollamaService: ollamaService
            )
            panelController = FloatingPanelController(viewModel: viewModel)
        }
        panelController?.toggle()
    }

    func showHistoryWindow() {
        if let existing = historyWindow, existing.isVisible {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let historyView = HistoryContainerView()
            .modelContainer(container)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Error History"
        window.center()
        window.contentView = NSHostingView(rootView: historyView)
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        historyWindow = window
    }
}

// MARK: - AppDelegate

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var appState: AppState!
    private var onboardingWindow: NSWindow?

    func setup(appState: AppState) {
        self.appState = appState
    }

    nonisolated func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            performSetup()
        }
    }

    private func performSetup() {
        guard appState != nil else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
                performSetup()
            }
            return
        }

        appState.ollamaService.startHealthChecks()
        _ = appState.accessibilityService.checkPermission()

        KeyboardShortcuts.onKeyUp(for: .togglePanel) { [weak self] in
            self?.appState.togglePanel()
        }

        let hasOnboarded = UserDefaults.standard.bool(forKey: "hasCompletedOnboarding")
        if !hasOnboarded || !appState.accessibilityService.isAccessibilityGranted {
            showOnboardingWindow()
        } else {
            appState.grammarCheckService.start()
        }
    }

    private func showOnboardingWindow() {
        let onboardingView = OnboardingView(
            accessibilityService: appState.accessibilityService,
            ollamaService: appState.ollamaService,
            onComplete: { [weak self] in
                self?.onboardingCompleted()
            }
        )

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 400),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.center()
        window.contentView = NSHostingView(rootView: onboardingView)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        onboardingWindow = window
    }

    private func onboardingCompleted() {
        appState.grammarCheckService.start()
        // Defer window close to avoid deallocating NSHostingView mid-action
        DispatchQueue.main.async { [self] in
            onboardingWindow?.orderOut(nil)
            onboardingWindow = nil
        }
    }
}

// MARK: - App

@main
struct QuillApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()

    private var menuBarIcon: String {
        let count = appState.grammarCheckService.corrections.count
        if count > 0 {
            return "exclamationmark.triangle.fill"
        } else if appState.grammarCheckService.isChecking {
            return "pencil.and.outline"
        } else {
            return "pencil.and.outline"
        }
    }

    var body: some Scene {
        MenuBarExtra("Quill", systemImage: menuBarIcon) {
            MenuBarView(
                ollamaService: appState.ollamaService,
                grammarCheckService: appState.grammarCheckService,
                accessibilityService: appState.accessibilityService,
                overlayController: appState.overlayController,
                onTogglePanel: { appState.togglePanel() },
                onShowHistory: { appState.showHistoryWindow() }
            )
            .onAppear {
                appDelegate.setup(appState: appState)
            }
        }
    }
}
