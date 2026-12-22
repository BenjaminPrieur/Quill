import Foundation
import Synchronization

/// Appends to one file per day and keeps a week of them. Safe to call from any thread.
///
/// Never pass it text the user wrote. Describe errors with `ErrorSummary`.
public final class DiagnosticLog: Sendable {
    public enum Level: String, Sendable { case info = "INFO", warning = "WARN", error = "ERROR" }

    private struct State {
        var day = ""
        var lastWritten: [String: Date] = [:]
    }

    public let directory: URL
    private let daysKept: Int
    private let maximumBytes: Int
    private let now: @Sendable () -> Date
    private let state = Mutex(State())

    public init(
        directory: URL, daysKept: Int = 7, maximumBytes: Int = 5_000_000, now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.directory = directory
        self.daysKept = daysKept
        self.maximumBytes = maximumBytes
        self.now = now
    }

    /// - Parameter interval: if set, the same level, area and message is written at most once in this many seconds.
    public func write(_ level: Level, _ area: String, _ message: String, atMostEvery interval: TimeInterval? = nil) {
        let date = now()
        state.withLock { state in
            if let interval {
                let key = "\(level.rawValue) \(area) \(message)"
                if let last = state.lastWritten[key], date.timeIntervalSince(last) < interval { return }
                state.lastWritten[key] = date
            }
            let day = Self.day(date)
            if day != state.day {
                state.day = day
                state.lastWritten = state.lastWritten.filter { date.timeIntervalSince($0.value) < 86_400 }
                prune(before: date)
            }
            let time = date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .current))
            let oneLine = message.split(whereSeparator: \.isNewline).joined(separator: " ")
            append(Data("\(time) \(level.rawValue) [\(area)] \(oneLine)\n".utf8), day: day)
        }
    }

    /// Every log file, oldest first.
    public var files: [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return all.filter { Self.day(of: $0) != nil }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    // MARK: - Files

    /// Written straight to disk: a buffer would lose the lines that explain a crash.
    private func append(_ data: Data, day: String) {
        let file = directory.appending(path: "Quill-\(day).log")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
        if size > 0, size + data.count > maximumBytes {
            // Sorts before the current file, and replaces an earlier overflow from the same day.
            let older = directory.appending(path: "Quill-\(day)-earlier.log")
            try? FileManager.default.removeItem(at: older)
            try? FileManager.default.moveItem(at: file, to: older)
        }
        let descriptor = open(file.path, O_WRONLY | O_CREAT | O_APPEND, 0o600)
        guard descriptor >= 0 else { return }
        defer { close(descriptor) }
        data.withUnsafeBytes { _ = Darwin.write(descriptor, $0.baseAddress, $0.count) }
    }

    private func prune(before date: Date) {
        let oldest = Self.day(date.addingTimeInterval(-86_400 * Double(daysKept - 1)))
        for file in files where Self.day(of: file).map({ $0 < oldest }) == true {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private static func day(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
    }

    private static func day(of file: URL) -> String? {
        file.lastPathComponent.wholeMatch(of: /Quill-(\d{4}-\d{2}-\d{2})(?:-earlier)?\.log/).map { String($0.1) }
    }
}
