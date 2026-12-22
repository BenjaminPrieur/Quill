import AppKit

/// Debug-only switches for end-to-end tests. Release builds ignore the environment.
@MainActor
enum TestHooks {
    /// Follow only this process, whether or not it is frontmost.
    static let targetApp: NSRunningApplication? = {
        #if DEBUG
        ProcessInfo.processInfo.environment["QUILL_TARGET_PID"]
            .flatMap(pid_t.init).flatMap(NSRunningApplication.init(processIdentifier:))
        #else
        nil
        #endif
    }()

    /// Writes what is underlined and where to the file named by QUILL_REPORT.
    static func report(_ marks: [OverlayMark]) {
        #if DEBUG
        guard let path = ProcessInfo.processInfo.environment["QUILL_REPORT"] else { return }
        let lines = marks.map { "\($0.suggestion.range) \($0.suggestion.category) \($0.suggestion.original) -> \($0.suggestion.replacements) \($0.rects)" }
        try? (lines.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
        #endif
    }

    /// Lets a test script show a card, accept everything or export without moving the real mouse.
    static func listen(_ state: AppState) {
        #if DEBUG
        guard targetApp != nil else { return }
        DistributedNotificationCenter.default().addObserver(
            forName: .init("com.bprieur.Quill.test.hover"), object: nil, queue: .main
        ) { note in
            let index = (note.object as? String).flatMap(Int.init) ?? 0
            MainActor.assumeIsolated { state.assistant.overlay.hover(index) }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: .init("com.bprieur.Quill.test.acceptAll"), object: nil, queue: .main
        ) { _ in
            Task { @MainActor in await state.assistant.acceptAll() }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: .init("com.bprieur.Quill.test.export"), object: nil, queue: .main
        ) { note in
            guard let path = note.object as? String else { return }
            Task { @MainActor in try? await Diagnostics.export(state, to: URL(filePath: path)) }
        }
        #endif
    }
}
