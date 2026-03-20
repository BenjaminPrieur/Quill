import Foundation

/// Simple in-app logger that keeps recent messages and writes to a file.
@MainActor
@Observable
final class QuillLogger {
    static let shared = QuillLogger()

    private(set) var recentLogs: [String] = []
    private let maxLogs = 20
    private let logFileURL: URL

    private init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let logsDir = home.appendingPathComponent("Library/Logs")
        try? FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)
        logFileURL = logsDir.appendingPathComponent("Quill.log")

        // Truncate on launch and write init marker
        let initMsg = "[\(ISO8601DateFormatter().string(from: Date()))] Logger initialized at \(logFileURL.path)\n"
        try? initMsg.write(to: logFileURL, atomically: false, encoding: .utf8)
    }

    func log(_ message: String) {
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let line = "[\(timestamp)] \(message)"

        // Print to stdout (visible in Terminal when running via `make run`)
        print(line)

        // Keep in memory for menu bar
        recentLogs.append(message)
        if recentLogs.count > maxLogs {
            recentLogs.removeFirst()
        }

        // Append to file
        if let data = (line + "\n").data(using: .utf8) {
            if FileManager.default.fileExists(atPath: logFileURL.path) {
                if let handle = FileHandle(forWritingAtPath: logFileURL.path) {
                    handle.seekToEndOfFile()
                    handle.write(data)
                    handle.closeFile()
                }
            } else {
                try? data.write(to: logFileURL)
            }
        }
    }

    var logFilePath: String { logFileURL.path }
}

/// Global shorthand
@MainActor
func qlog(_ message: String) {
    QuillLogger.shared.log(message)
}
