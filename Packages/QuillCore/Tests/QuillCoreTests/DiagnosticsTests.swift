import Foundation
import Synchronization
import Testing
@testable import QuillCore

private final class Clock: Sendable {
    private let date = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
    var now: Date { date.withLock { $0 } }
    func advance(_ seconds: TimeInterval) { date.withLock { $0 += seconds } }
}

private func temporaryDirectory() -> URL {
    URL.temporaryDirectory.appending(path: "QuillTests-\(UUID().uuidString)", directoryHint: .isDirectory)
}

@Suite struct DiagnosticLogTests {
    private let directory = temporaryDirectory()
    private let clock = Clock()

    private func makeLog(maximumBytes: Int = 5_000_000) -> DiagnosticLog {
        DiagnosticLog(directory: directory, maximumBytes: maximumBytes, now: { [clock] in clock.now })
    }

    private func lines(_ log: DiagnosticLog) throws -> [String] {
        try log.files.flatMap { try String(contentsOf: $0, encoding: .utf8).split(separator: "\n").map(String.init) }
    }

    @Test func aNewSessionKeepsThePreviousOne() throws {
        makeLog().write(.info, "App", "first")
        let log = makeLog()
        log.write(.error, "App", "second")
        let written = try lines(log)
        #expect(written.count == 2)
        #expect(written[0].hasSuffix("INFO [App] first"))
        #expect(written[1].hasSuffix("ERROR [App] second"))
    }

    @Test func oldDaysAreRemovedWhileRunning() {
        let log = makeLog()
        for _ in 0..<10 {
            log.write(.info, "App", "day")
            clock.advance(86_400)
        }
        #expect(log.files.count == 7)
    }

    @Test func otherFilesAreNeverRemoved() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let other = directory.appending(path: "notes.log")
        try Data("keep".utf8).write(to: other)
        makeLog().write(.info, "App", "x")
        #expect(FileManager.default.fileExists(atPath: other.path))
    }

    @Test func aBusyDayStaysWithinItsLimitAndKeepsTheLatestLines() throws {
        let log = makeLog(maximumBytes: 500)
        for index in 0..<100 { log.write(.info, "App", "line \(index)") }
        let size = try log.files.map { try Data(contentsOf: $0).count }.reduce(0, +)
        #expect(size <= 1_000)
        #expect(try lines(log).last?.hasSuffix("line 99") == true)
        #expect(log.files.count == 2)
    }

    @Test func repeatsAreLimitedPerMessage() throws {
        let log = makeLog()
        for _ in 0..<50 {
            log.write(.warning, "Field", "Slack: no value", atMostEvery: 600)
            log.write(.warning, "Field", "Notes: no value", atMostEvery: 600)
            clock.advance(1)
        }
        #expect(try lines(log).count == 2)
        clock.advance(600)
        log.write(.warning, "Field", "Slack: no value", atMostEvery: 600)
        #expect(try lines(log).count == 3)
    }

    @Test func aMessageStaysOnOneLine() throws {
        let log = makeLog()
        log.write(.info, "App", "a\nb")
        #expect(try lines(log).count == 1)
    }

    @Test func threadsDoNotMixLines() async throws {
        let log = makeLog()
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<200 { group.addTask { log.write(.info, "App", "line \(index) end") } }
        }
        let written = try lines(log)
        #expect(written.count == 200)
        #expect(written.allSatisfy { $0.hasSuffix(" end") })
    }
}

@Suite struct ErrorSummaryTests {
    private struct Context { let debugDescription: String }
    private enum ModelError: LocalizedError {
        case refused(Context), offline
        var errorDescription: String? { "my secret text" }
    }

    @Test func namesTheCaseButNeverThePayload() {
        let summary = ErrorSummary.describe(ModelError.refused(Context(debugDescription: "my secret text")))
        #expect(summary.contains("(refused)"))
        #expect(!summary.contains("secret"))
        #expect(!ErrorSummary.describe(ModelError.offline).contains("secret"))
    }

    @Test func includesTheCauseWithoutItsMessage() {
        let cause = NSError(domain: "NSSQLiteErrorDomain", code: 11, userInfo: [NSLocalizedDescriptionKey: "my secret text"])
        let error = NSError(domain: NSCocoaErrorDomain, code: 256, userInfo: [
            NSUnderlyingErrorKey: cause, NSLocalizedDescriptionKey: "my secret text"
        ])
        #expect(ErrorSummary.describe(error) == "NSCocoaErrorDomain 256, caused by NSSQLiteErrorDomain 11")
    }
}

@Suite struct CrashReportTests {
    private func write(_ text: String, _ name: String, in directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: directory.appending(path: name))
    }

    private func report(id: String, bundle: String = "com.bprieur.Quill", type: String = "309", hour: String = "10") -> String {
        """
        {"bundleID":"\(bundle)","bug_type":"\(type)","incident_id":"\(id)","timestamp":"2026-12-22 \(hour):00:00.00 +0100","app_version":"1.0.0"}
        {"exception":{"type":"EXC_BREAKPOINT","signal":"SIGTRAP"},"usedImages":[{"name":"Quill"},{"name":"AppKit"}],
        "threads":[{"frames":[{"imageIndex":0,"symbol":"idle"}]},{"triggered":true,"frames":[{"imageIndex":1},{"imageIndex":1,"symbol":"-[NSWindow setContentView:]"}]}]}
        """
    }

    @Test func findsOnlyThisAppsCrashes() throws {
        let directory = temporaryDirectory()
        try write(report(id: "B", hour: "12"), "Quill-2.ips", in: directory)
        try write(report(id: "A"), "Quill-1.ips", in: directory.appending(path: "Retired"))
        try write(report(id: "C", bundle: "com.other.Quill"), "Quill-3.ips", in: directory)
        try write(report(id: "D", type: "298"), "Quill-4.ips", in: directory)
        try write("not json", "Quill-5.ips", in: directory)
        let found = CrashReports.find(in: directory, bundleID: "com.bprieur.Quill")
        #expect(found.map(\.id) == ["A", "B"])
        #expect(found.first?.summary == "EXC_BREAKPOINT SIGTRAP in AppKit -[NSWindow setContentView:]")
    }

    @Test func aMissingFolderIsNotAnError() {
        #expect(CrashReports.find(in: temporaryDirectory(), bundleID: "x").isEmpty)
    }
}
