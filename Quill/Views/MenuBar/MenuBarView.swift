import SwiftUI

struct MenuBarView: View {
    let ollamaService: OllamaService
    let grammarCheckService: GrammarCheckService
    let accessibilityService: AccessibilityService
    let overlayController: ErrorOverlayController
    let onTogglePanel: () -> Void
    let onShowHistory: () -> Void

    var body: some View {
        ollamaStatusItem
        monitoringStatusItem

        Divider()

        Toggle("Enable Grammar Checking", isOn: Binding(
            get: { grammarCheckService.isEnabled },
            set: { newValue in
                grammarCheckService.isEnabled = newValue
                if newValue {
                    grammarCheckService.start()
                } else {
                    grammarCheckService.stop()
                }
            }
        ))

        Button("Check Now") {
            Task {
                await grammarCheckService.checkCurrentText()
            }
        }

        Divider()

        Button("Show Corrections Panel") {
            onTogglePanel()
        }
        .keyboardShortcut("g", modifiers: [.command, .shift])

        Button("Error History") {
            onShowHistory()
        }

        Divider()

        Button("Test Overlay") {
            overlayController.showTestHighlight()
        }

        Menu("Blacklisted Apps") {
            let sortedIDs = accessibilityService.blacklistedBundleIDs.sorted()
            if sortedIDs.isEmpty {
                Text("No blacklisted apps")
            } else {
                ForEach(sortedIDs, id: \.self) { bundleID in
                    Button("Remove: \(bundleID)") {
                        accessibilityService.blacklistedBundleIDs.remove(bundleID)
                    }
                }
            }

            Divider()

            if let frontApp = NSWorkspace.shared.frontmostApplication,
               let bundleID = frontApp.bundleIdentifier,
               bundleID != Bundle.main.bundleIdentifier {
                Button("Blacklist \(frontApp.localizedName ?? bundleID)") {
                    accessibilityService.blacklistedBundleIDs.insert(bundleID)
                }
            }
        }

        Menu("Recent Logs") {
            let logs = QuillLogger.shared.recentLogs
            if logs.isEmpty {
                Text("No logs yet")
            } else {
                ForEach(Array(logs.suffix(10).enumerated()), id: \.offset) { _, log in
                    Text(log).font(.caption)
                }
            }

            Divider()

            Button("Open Log File") {
                NSWorkspace.shared.open(URL(fileURLWithPath: QuillLogger.shared.logFilePath))
            }
        }

        Divider()

        Button("Quit Quill") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    @ViewBuilder
    private var ollamaStatusItem: some View {
        let (statusText, statusColor) = ollamaStatusInfo
        HStack {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)
            Text(statusText)
        }
    }

    @ViewBuilder
    private var monitoringStatusItem: some View {
        if grammarCheckService.isChecking {
            HStack {
                ProgressView().controlSize(.small)
                Text("Checking...")
            }
        } else if let error = grammarCheckService.lastError {
            Text("Error: \(error)")
                .foregroundStyle(.red)
        } else if !grammarCheckService.corrections.isEmpty {
            Text("Last: \(grammarCheckService.corrections.count) corrections found")
        } else if accessibilityService.isMonitoring {
            Text("Monitoring: \(accessibilityService.currentText.prefix(30))...")
                .foregroundStyle(.secondary)
        }
    }

    private var ollamaStatusInfo: (String, Color) {
        switch ollamaService.status {
        case .available: ("Ollama: Connected", .green)
        case .unavailable: ("Ollama: Unavailable", .red)
        case .checking: ("Ollama: Checking...", .yellow)
        case .unknown: ("Ollama: Unknown", .gray)
        }
    }
}
