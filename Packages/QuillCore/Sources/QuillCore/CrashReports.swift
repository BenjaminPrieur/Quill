import Foundation

/// A crash report written by macOS.
public struct CrashReport: Sendable, Equatable {
    public let id: String
    public let file: URL
    /// When it happened, as macOS wrote it.
    public let time: String
    public let version: String
    /// For example "EXC_BREAKPOINT SIGTRAP in AppKit -[NSWindow setContentView:]".
    public let summary: String
}

public enum CrashReports {
    public static let directory = URL.libraryDirectory.appending(path: "Logs/DiagnosticReports", directoryHint: .isDirectory)

    /// Crashes of the given app, oldest first. Unreadable files are skipped.
    public static func find(in directory: URL = directory, bundleID: String) -> [CrashReport] {
        // macOS moves reports it has sent to Apple into "Retired".
        [directory, directory.appending(path: "Retired")]
            .flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
            .filter { $0.pathExtension == "ips" }
            .compactMap { read($0, bundleID: bundleID) }
            .sorted { $0.time < $1.time }
    }

    private struct Header: Decodable {
        let bundleID: String?
        let bug_type: String?
        let incident_id: String
        let timestamp: String
        let app_version: String?
    }

    private struct Body: Decodable {
        struct Exception: Decodable { let type: String?; let signal: String? }
        struct Frame: Decodable { let imageIndex: Int?; let symbol: String? }
        struct Thread: Decodable { let triggered: Bool?; let frames: [Frame]? }
        struct Image: Decodable { let name: String? }
        let exception: Exception?
        let threads: [Thread]?
        let usedImages: [Image]?
    }

    /// The file is a one-line JSON header followed by a JSON body.
    private static func read(_ file: URL, bundleID: String) -> CrashReport? {
        guard let data = try? Data(contentsOf: file), let end = data.firstIndex(of: 10),
              let header = try? JSONDecoder().decode(Header.self, from: data[..<end]),
              header.bundleID == bundleID, header.bug_type == "309" else { return nil }
        let body = try? JSONDecoder().decode(Body.self, from: data[(end + 1)...])
        return CrashReport(
            id: header.incident_id, file: file, time: header.timestamp,
            version: header.app_version ?? "?", summary: body.map(summary) ?? "unreadable details"
        )
    }

    private static func summary(_ body: Body) -> String {
        let kind = [body.exception?.type, body.exception?.signal].compactMap(\.self).joined(separator: " ")
        let frames = body.threads?.first { $0.triggered == true }?.frames ?? []
        guard let frame = frames.first(where: { $0.symbol != nil }) ?? frames.first else { return kind }
        let images = body.usedImages ?? []
        let image = frame.imageIndex.flatMap { images.indices.contains($0) ? images[$0].name : nil }
        return ([kind, "in"] + [image, frame.symbol].compactMap(\.self)).joined(separator: " ")
    }
}
