import SwiftUI

struct MenuBarView: View {
    let state: AppState

    private var assistant: WritingAssistant { state.assistant }
    private var settings: SettingsStore { state.settings }

    var body: some View {
        Text(status)
        Divider()

        if !assistant.isTrusted {
            Button("Finish Setup…") { state.showOnboarding() }
        }
        Toggle("Check My Writing", isOn: Binding(get: { settings.isEnabled }, set: { settings.isEnabled = $0 }))
        if settings.isPaused {
            Button("Resume") { settings.pausedUntil = nil }
        } else {
            Button("Pause for 1 Hour") { settings.pausedUntil = .now + 3_600 }
        }
        if let id = assistant.bundleID {
            Toggle("Check in \(assistant.appName)", isOn: Binding(
                get: { !settings.disabledApps.contains(id) },
                set: { if $0 { settings.disabledApps.remove(id) } else { settings.disabledApps.insert(id) } }
            ))
        }
        Divider()

        Button("Open Assistant") { assistant.overlay.openAssistant() }.disabled(assistant.field == nil)
        Button("Writing History…") { state.showHistory() }
        Button("Settings…") { state.showSettings() }.keyboardShortcut(",")
        Divider()

        Button("Open Log File") { NSWorkspace.shared.open(URL(fileURLWithPath: QuillLogger.shared.logFilePath)) }
        Button("Quit Quill") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }

    private var status: String {
        if !assistant.isTrusted { return "Accessibility access needed" }
        if !settings.isEnabled { return "Off" }
        if let until = settings.pausedUntil, settings.isPaused {
            return "Paused until \(until.formatted(date: .omitted, time: .shortened))"
        }
        if case .unavailable(let reason) = assistant.model.status { return "Spelling only: \(reason)" }
        guard assistant.field != nil else { return "Ready" }
        let count = assistant.suggestions.count
        return count == 0 ? "No issues in \(assistant.appName)" : "\(count) suggestion\(count == 1 ? "" : "s") in \(assistant.appName)"
    }
}
