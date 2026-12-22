import SwiftUI

struct OnboardingView: View {
    let assistant: WritingAssistant
    let onComplete: () -> Void

    @State private var hasStarted = false
    @State private var isTrusted = AXIsProcessTrusted()

    var body: some View {
        Group {
            if isTrusted { done } else if hasStarted { permission } else { welcome }
        }
        .frame(minWidth: 480, minHeight: 400)
        .task {
            while !Task.isCancelled, !isTrusted {
                try? await Task.sleep(for: .seconds(1))
                isTrusted = AXIsProcessTrusted()
            }
        }
    }

    private var welcome: some View {
        OnboardingStepView(
            systemImage: "pencil.and.outline", title: "Welcome to Quill",
            description: "Quill checks your writing in every app: spelling, grammar, clarity and tone. Everything runs on your Mac."
        ) {
            Button("Get Started") { hasStarted = true }.buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    private var permission: some View {
        OnboardingStepView(
            systemImage: "hand.raised.fill", title: "Allow Accessibility Access",
            description: "Quill needs it to read the text field you are typing in and to apply the fixes you accept. Password fields are never read."
        ) {
            Button("Open System Settings", action: openAccessibilitySettings)
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Label("Waiting for access…", systemImage: "clock").font(.caption).foregroundStyle(.secondary)
            Text(settingsHint).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }

    private var settingsHint: String {
        // macOS 27 renamed the Accessibility page.
        let page = if #available(macOS 27, *) { "System & App Protection Override" } else { "Accessibility" }
        return "Allow Quill under “\(page)”.\nAlready there? Remove it with −, then add it again."
    }

    private func openAccessibilitySettings() {
        // Adds Quill to the list. macOS shows its own prompt only the first time, so the
        // settings page is always opened as well.
        // The key is the value of kAXTrustedCheckOptionPrompt, which Swift 6 sees as unsafe global state.
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private var done: some View {
        OnboardingStepView(
            systemImage: "checkmark.circle.fill", title: "You're All Set",
            description: modelNote ?? "Write anywhere. Hover an underline to fix it, or click the round button for rewrites and tone."
        ) {
            Button("Start Writing", action: onComplete).buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    private var modelNote: String? {
        guard case .unavailable(let reason) = assistant.model.status else { return nil }
        return "Spelling works now. For grammar, clarity and rewrites: \(reason.prefix(1).lowercased() + reason.dropFirst())."
    }
}
