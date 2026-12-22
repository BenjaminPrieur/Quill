import AppKit
import QuillCore

/// What Quill keeps on disk to explain a problem later. It stays on this Mac.
///
/// Never log text from a field, a suggestion or a window title, nor an error's own message.
enum Diagnostics {
    static let log = DiagnosticLog(directory: URL.libraryDirectory.appending(path: "Logs/Quill", directoryHint: .isDirectory))

    /// For problems that would otherwise be logged on every read of a field.
    static let repeatInterval: TimeInterval = 600

    /// Runs `body` and logs why it failed.
    static func attempt<T>(_ area: String, _ action: String, _ body: () throws -> T) -> T? {
        do {
            return try body()
        } catch {
            log.write(.error, area, "\(action) failed: \(ErrorSummary.describe(error))")
            return nil
        }
    }

    // MARK: - Crashes

    /// Logs crashes macOS reported since the last look, each one once.
    @MainActor
    static func recordNewCrashes() async {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let found = await Task.detached(priority: .utility) { CrashReports.find(bundleID: bundleID) }.value
        let key = "loggedCrashes"
        let known = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        for crash in found where !known.contains(crash.id) {
            log.write(.error, "Crash", "Quill \(crash.version) crashed at \(crash.time): \(crash.summary) [\(crash.file.lastPathComponent)]")
        }
        UserDefaults.standard.set(found.map(\.id), forKey: key)
    }

    // MARK: - Export

    /// Asks where to save, then writes a zip of the logs, crash reports and a summary.
    @MainActor
    static func askAndExport(_ state: AppState) {
        NSApp.activate()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.zip]
        panel.nameFieldStringValue = "Quill Diagnostics \(Date.now.formatted(.iso8601.year().month().day())).zip"
        panel.message = "Contains logs, crash reports and settings. Never the text you write."
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        Task {
            do {
                try await export(state, to: destination)
                NSWorkspace.shared.activateFileViewerSelecting([destination])
            } catch {
                log.write(.error, "Export", "Failed: \(ErrorSummary.describe(error))")
                NSAlert(error: error).runModal()
            }
        }
    }

    @MainActor
    static func export(_ state: AppState, to destination: URL) async throws {
        await recordNewCrashes()
        let summary = summary(state)
        let bundleID = Bundle.main.bundleIdentifier ?? ""
        try await Task.detached(priority: .userInitiated) {
            let files = FileManager.default
            let work = files.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            defer { try? files.removeItem(at: work) }
            let folder = work.appending(path: "Quill Diagnostics", directoryHint: .isDirectory)
            let crashes = folder.appending(path: "Crashes", directoryHint: .isDirectory)
            try files.createDirectory(at: crashes, withIntermediateDirectories: true)
            try Data(summary.utf8).write(to: folder.appending(path: "Summary.txt"))
            for file in log.files { try files.copyItem(at: file, to: folder.appending(path: file.lastPathComponent)) }
            for crash in CrashReports.find(bundleID: bundleID) {
                try files.copyItem(at: crash.file, to: crashes.appending(path: crash.file.lastPathComponent))
            }
            try zip(folder, to: destination)
        }.value
    }

    /// Reading a folder "for uploading" makes the system zip it.
    private static func zip(_ folder: URL, to destination: URL) throws {
        var coordinationError: NSError?
        var result: Result<Void, any Error> = .success(())
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &coordinationError) { archive in
            result = Result { try Data(contentsOf: archive).write(to: destination, options: .atomic) }
        }
        if let coordinationError { throw coordinationError }
        try result.get()
    }

    // MARK: - Summary

    static var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] ?? "?") (\(info?["CFBundleVersion"] ?? "?"))"
    }

    /// Words from the dictionary and dismissed suggestions are text the user wrote: only counts here.
    @MainActor
    private static func summary(_ state: AppState) -> String {
        let settings = state.settings
        let process = ProcessInfo.processInfo
        let displays = NSScreen.screens.map { "\(Int($0.frame.width))x\(Int($0.frame.height))@\(Int($0.backingScaleFactor))x" }
        return """
            Quill \(version)
            macOS \(process.operatingSystemVersionString)
            Memory: \(process.physicalMemory / 1_073_741_824) GB
            Displays: \(displays.joined(separator: ", "))
            Exported: \(Date.now.formatted(.iso8601))

            Accessibility access: \(AXIsProcessTrusted() ? "granted" : "missing")
            Language model: \(state.assistant.model.status.summary)
            Checking: \(!settings.isEnabled ? "off" : settings.isPaused ? "paused" : "on")
            Clarity: \(settings.showsClarity), punctuation: \(settings.flagsPunctuation), button when clean: \(settings.showsWidgetWhenClean)
            Languages: \(settings.languages.isEmpty ? "automatic" : settings.languages.joined(separator: ", "))
            Opens at login: \(settings.launchesAtLogin)
            Dictionary: \(settings.dictionary.count) words, dismissed: \(settings.dismissed.count), apps turned off: \(settings.disabledApps.count)

            Last 7 days: \(state.history.checkSummary(since: .now - 7 * 86_400))

            """
    }
}
