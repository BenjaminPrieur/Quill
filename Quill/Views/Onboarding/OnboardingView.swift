import SwiftUI

struct OnboardingView: View {
    let accessibilityService: AccessibilityService
    let ollamaService: OllamaService
    var onComplete: (() -> Void)?

    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @State private var currentStep = 0
    @State private var isPollingPermission = false

    var body: some View {
        VStack {
            TabView(selection: $currentStep) {
                welcomeStep.tag(0)
                accessibilityStep.tag(1)
                ollamaStep.tag(2)
                doneStep.tag(3)
            }
            .tabViewStyle(.automatic)
            .animation(.easeInOut, value: currentStep)
        }
    }

    // MARK: - Step 0: Welcome

    private var welcomeStep: some View {
        OnboardingStepView(
            systemImage: "pencil.and.outline",
            title: "Welcome to Quill",
            description: "System-wide grammar checking powered by local AI. Quill watches what you type and helps you write better English — all privately, on your Mac."
        ) {
            Button("Get Started") {
                currentStep = 1
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }

    // MARK: - Step 1: Accessibility

    private var accessibilityStep: some View {
        OnboardingStepView(
            systemImage: accessibilityService.isAccessibilityGranted
                ? "checkmark.shield.fill"
                : "hand.raised.fill",
            title: "Accessibility Access",
            description: "Quill needs Accessibility permission to read text from other apps. This stays on your Mac — nothing is sent to the internet."
        ) {
            if accessibilityService.isAccessibilityGranted {
                Label("Permission Granted", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.headline)

                Button("Continue") {
                    isPollingPermission = false
                    currentStep = 2
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else {
                Button("Open Accessibility Settings") {
                    // Open System Settings to the Accessibility pane
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    isPollingPermission = true
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                VStack(alignment: .leading, spacing: 4) {
                    Text("In System Settings:")
                        .font(.caption.weight(.semibold))
                    Text("1. Click the **+** button")
                        .font(.caption)
                    Text("2. Navigate to Quill (or drag it from Finder)")
                        .font(.caption)
                    Text("3. Enable the toggle next to Quill")
                        .font(.caption)
                }
                .foregroundStyle(.secondary)
                .padding(10)
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 8))

                if isPollingPermission {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Waiting for permission...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .task(id: isPollingPermission) {
            guard isPollingPermission else { return }
            while !Task.isCancelled && !accessibilityService.isAccessibilityGranted {
                try? await Task.sleep(for: .seconds(1))
                _ = accessibilityService.checkPermission()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            let granted = accessibilityService.checkPermission()
            print("[Quill] App became active — granted=\(granted), observed=\(accessibilityService.isAccessibilityGranted)")
            if granted {
                isPollingPermission = false
            }
        }
    }

    // MARK: - Step 2: Ollama

    private var ollamaStep: some View {
        OnboardingStepView(
            systemImage: ollamaService.status == .available
                ? "cpu.fill"
                : "exclamationmark.triangle.fill",
            title: "Ollama Setup",
            description: "Quill uses Ollama to run a local AI model for grammar checking. No cloud, no subscription."
        ) {
            if ollamaService.status == .available {
                Label("Ollama is running with \(Constants.ollamaModel)", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.headline)

                Button("Continue") {
                    currentStep = 3
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("1. Install Ollama from **ollama.ai**")
                    Text("2. Run: `ollama pull \(Constants.ollamaModel)`")
                    Text("3. Make sure Ollama is running")
                }
                .font(.callout)
                .padding()
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 8))

                Button("Check Again") {
                    Task { await ollamaService.checkAvailability() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
    }

    // MARK: - Step 3: Done

    private var doneStep: some View {
        OnboardingStepView(
            systemImage: "checkmark.circle.fill",
            title: "You're All Set!",
            description: "Quill will monitor your typing and show corrections in a floating panel. Use Cmd+Shift+G to toggle it anytime."
        ) {
            Button("Start Using Quill") {
                hasCompletedOnboarding = true
                if let onComplete {
                    onComplete()
                } else {
                    NSApp.keyWindow?.close()
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }
}
