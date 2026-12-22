import AppKit
import QuillCore

/// Follows the focused field, keeps its suggestions current and applies the ones you accept.
@MainActor
@Observable
final class WritingAssistant {
    enum Activity { case idle, checking, limited }

    private(set) var field: FieldSnapshot?
    private(set) var suggestions: [Suggestion] = []
    private(set) var activity = Activity.idle
    private(set) var appName = ""
    private(set) var bundleID: String?
    /// Short feedback shown in the panel, for example when an app refuses an edit.
    private(set) var notice: String?
    private(set) var isTrusted = AXIsProcessTrusted()

    let settings: SettingsStore
    let model = WritingModel()

    @ObservationIgnored let worker = AXWorker()
    @ObservationIgnored private let speller = SpellEngine()
    @ObservationIgnored private let history: HistoryStore
    @ObservationIgnored private lazy var tracker = FocusTracker(worker: worker)
    @ObservationIgnored private(set) lazy var overlay = OverlayController(assistant: self)

    @ObservationIgnored private var document = Document()
    @ObservationIgnored private var language: String?
    @ObservationIgnored private var readTask: Task<Void, Never>?
    @ObservationIgnored private var needsAnotherRead = false
    @ObservationIgnored private var modelTask: Task<Void, Never>?
    @ObservationIgnored private var layoutTask: Task<Void, Never>?
    @ObservationIgnored private var settleTask: Task<Void, Never>?
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var lastEdit = ContinuousClock.now
    @ObservationIgnored private var recordedAsIgnored = Set<String>()
    @ObservationIgnored private var isApplying = false
    @ObservationIgnored private var isRunning = false

    init(settings: SettingsStore, history: HistoryStore) {
        self.settings = settings
        self.history = history
        settings.onChange = { [weak self] in self?.settingsChanged(needsRecheck: $0) }
    }

    // MARK: - Lifecycle

    func start() {
        isTrusted = AXIsProcessTrusted()
        guard isTrusted, !isRunning else { return }
        isRunning = true
        Diagnostics.log.write(.info, "Assistant", "Started")
        tracker.onProblem = { [weak self] problem in
            guard let self, let app = tracker.app, settings.isActive(for: app.bundleIdentifier) else { return }
            Diagnostics.log.write(
                .warning, "Focus", "\(app.localizedName ?? "Unknown app"): \(problem)", atMostEvery: Diagnostics.repeatInterval
            )
        }
        tracker.onEvent = { [weak self] in self?.handle($0) }
        tracker.start()
        // Catches what no app notifies about, such as a page moving by itself.
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(700))
                guard let self else { return }
                if self.field != nil { self.read() }
            }
        }
    }

    func stop() {
        isRunning = false
        watchdog?.cancel()
        tracker.stop()
        leaveField()
    }

    private func settingsChanged(needsRecheck: Bool) {
        guard isRunning else { return }
        guard settings.isActive(for: bundleID) else { return leaveField() }
        if needsRecheck {
            document.invalidate()
            checkSpelling()
            scheduleModel(after: .milliseconds(200))
        }
        read()
        refresh()
    }

    // MARK: - Events

    private func handle(_ event: FocusTracker.Event) {
        switch event {
        case .appChanged:
            leaveField()
            appName = tracker.app?.localizedName ?? ""
            bundleID = tracker.app?.bundleIdentifier
            read()
        case .content:
            read()
        case .moved, .scrolled:
            guard field != nil else { return }
            overlay.hideMarks()
            settleTask?.cancel()
            settleTask = Task {
                try? await Task.sleep(for: .milliseconds(140))
                guard !Task.isCancelled else { return }
                read()
            }
        }
    }

    /// Reads the field, one read at a time. Events during a read trigger exactly one more.
    private func read() {
        guard isRunning, !isApplying, let app = tracker.app, settings.isActive(for: bundleID) else { return }
        let pid = app.processIdentifier
        let name = app.localizedName ?? "Unknown app"
        guard readTask == nil else { needsAnotherRead = true; return }
        readTask = Task {
            // Slack and others report no focused field once the panel is clicked.
            let kept = overlay.isAssistantOpen ? field?.element : nil
            let snapshot = await worker.readField(pid: pid, app: name, keeping: kept)
            readTask = nil
            if pid == tracker.app?.processIdentifier, !isApplying { received(snapshot) }
            if needsAnotherRead { needsAnotherRead = false; read() }
        }
    }

    private func received(_ snapshot: FieldSnapshot?) {
        guard let snapshot else {
            if field != nil {
                if overlay.isAssistantOpen {
                    Diagnostics.log.write(.info, "Field", "\(appName): the field is gone, closing the panel")
                }
                leaveField()
            }
            return
        }
        let isNewField = snapshot.element != field?.element
        if isNewField {
            leaveField()
            tracker.watch(snapshot.element)
            overlay.prepare(for: snapshot)
        }
        let textChanged = snapshot.text != document.text
        let moved = snapshot != field
        field = snapshot

        if textChanged {
            notice = nil
            if !isNewField { lastEdit = .now }
            document.update(text: snapshot.text)
            language = LanguageDetector.detect(snapshot.text, allowed: settings.languages)
            checkSpelling()
            scheduleModel(after: isNewField ? .milliseconds(150) : .milliseconds(650))
        }
        if textChanged || moved { refresh() } else { layout() }
    }

    private func leaveField() {
        for suggestion in suggestions
        where suggestion.category.isCorrectness && recordedAsIgnored.insert(suggestion.key).inserted {
            history.record(suggestion, .ignored, app: appName)
        }
        modelTask?.cancel()
        layoutTask?.cancel()
        settleTask?.cancel()
        tracker.watch(nil)
        field = nil
        suggestions = []
        activity = .idle
        notice = nil
        document = Document()
        overlay.hideAll()
    }

    // MARK: - Checking

    private func checkSpelling() {
        let options = settings.checkOptions
        for sentence in document.needingSpeller where !ProtectedText.looksLikeCode(sentence.text) {
            document.setSpeller(speller.check(sentence.text, language: language(of: sentence), options: options), for: sentence.text)
        }
    }

    /// A long sentence can be in a different language from the rest of the text.
    private func language(of sentence: Sentence) -> String? {
        sentence.text.count > 40
            ? LanguageDetector.detect(sentence.text, allowed: settings.languages) ?? language
            : language
    }

    private func scheduleModel(after delay: Duration) {
        modelTask?.cancel()
        modelTask = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await runModel()
        }
    }

    private func runModel() async {
        guard field != nil else { return }
        refresh() // The pause ended: the last word can be shown now.
        guard model.status == .ready, model.supports(language) else {
            let reason = model.status == .ready ? "language \(language ?? "?") is not supported" : model.status.summary
            Diagnostics.log.write(.warning, "Model", "Spelling only: \(reason)", atMostEvery: Diagnostics.repeatInterval)
            activity = .limited
            refresh()
            return
        }
        let options = settings.checkOptions
        let caret = field?.caret ?? 0

        for sentence in document.needingModel(near: caret).prefix(150) {
            guard isWorthChecking(sentence.text) else { document.setModel([], for: sentence.text); continue }
            activity = .checking
            overlay.updateWidget()
            let start = ContinuousClock.now
            do {
                let corrected = try await model.proofread(sentence.text)
                guard !Task.isCancelled else { return }
                let language = language(of: sentence)
                let found = SuggestionBuilder.fromModel(sentence: sentence.text, corrected: corrected, options: options) {
                    speller.isMisspelled($0, language: language)
                } ?? document.spellerSuggestions(for: sentence.text)
                document.setModel(found, for: sentence.text)
                log(start, sentence.text, found.count, failed: false)
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                // Keep the speller's results for this sentence and move on.
                document.setModel(document.spellerSuggestions(for: sentence.text), for: sentence.text)
                log(start, sentence.text, 0, failed: true)
                logModelFailure("Proofreading", error)
            }
            refresh()
        }

        if settings.showsClarity {
            for sentence in document.needingClarity(near: caret).prefix(20) {
                activity = .checking
                overlay.updateWidget()
                var rewritten: String?
                do { rewritten = try await model.tighten(sentence.text) } catch { logModelFailure("Clarity", error) }
                guard !Task.isCancelled else { return }
                document.setClarity(rewritten.flatMap { SuggestionBuilder.clarity(sentence: sentence.text, rewritten: $0) }, for: sentence.text)
                refresh()
            }
        }
        activity = .idle
        overlay.updateWidget()
    }

    /// Typing cancels requests all the time, so those are not failures.
    func logModelFailure(_ action: String, _ error: any Error) {
        guard !Task.isCancelled, !(error is CancellationError) else { return }
        Diagnostics.log.write(
            .error, "Model", "\(action) failed in \(appName): \(ErrorSummary.describe(error))", atMostEvery: 60
        )
    }

    private func isWorthChecking(_ text: String) -> Bool {
        text.count <= 1_500 && text.split(separator: " ").count >= 2 && !ProtectedText.looksLikeCode(text)
    }

    private func log(_ start: ContinuousClock.Instant, _ text: String, _ count: Int, failed: Bool) {
        let elapsed = (ContinuousClock.now - start) / .milliseconds(1)
        if elapsed > Double(Constants.latencyP95WarningMs) {
            Diagnostics.log.write(.warning, "Model", "Slow check in \(appName): \(Int(elapsed)) ms for \(text.count) characters")
        }
        history.recordCheck(milliseconds: Int(elapsed), characters: text.count, corrections: count, app: appName, failed: failed)
    }

    // MARK: - Showing

    private func refresh() {
        let isTyping = ContinuousClock.now - lastEdit < .milliseconds(600)
        let updated = document.suggestions(dismissed: settings.dismissed, typingCaret: isTyping ? field?.caret : nil)
            .filter {
                (settings.showsClarity || $0.category != .rephrase)
                    && !settings.dictionary.contains($0.original.lowercased())
            }
        if updated != suggestions { suggestions = updated }
        layout()
    }

    private func layout() {
        guard let field else { return }
        let current = suggestions
        layoutTask?.cancel()
        layoutTask = Task {
            let rects = await worker.rects(for: current.map(\.range), in: field, app: appName)
            guard !Task.isCancelled, self.field == field, self.suggestions == current else { return }
            overlay.show(zip(current, rects).map { OverlayMark(suggestion: $0, rects: $1) }, in: field)
        }
    }

    // MARK: - Acting on suggestions

    func accept(_ suggestion: Suggestion, replacement: String? = nil) async {
        let replacement = replacement ?? suggestion.replacements.first ?? ""
        if await apply(suggestion.range, original: suggestion.original, replacement: replacement) {
            history.record(suggestion, .accepted, app: appName)
        }
    }

    /// Applies every correctness fix, last to first so earlier positions stay valid.
    func acceptAll() async {
        for suggestion in suggestions.filter(\.category.isCorrectness).reversed() {
            guard await apply(suggestion.range, original: suggestion.original, replacement: suggestion.replacements.first ?? "") else { return }
            history.record(suggestion, .accepted, app: appName)
        }
    }

    func dismiss(_ suggestion: Suggestion) {
        history.record(suggestion, .dismissed, app: appName)
        suggestions.removeAll { $0.id == suggestion.id }
        settings.dismissed.insert(suggestion.key)
    }

    func addToDictionary(_ suggestion: Suggestion) {
        suggestions.removeAll { $0.id == suggestion.id }
        settings.dictionary.insert(suggestion.original.lowercased())
    }

    /// - Returns: whether the text now reads as intended.
    @discardableResult
    func apply(_ range: NSRange, original: String, replacement: String) async -> Bool {
        guard let field, !isApplying else { return false }
        isApplying = true
        overlay.hideMarks()
        let start = ContinuousClock.now
        let result = await worker.replace(range, original: original, with: replacement, in: field)
        let outcome = result.outcome
        isApplying = false
        Diagnostics.log.write(
            outcome == .applied ? .info : .warning, "Apply",
            "\(outcome) in \(appName): \(result.detail), \(field.isWeb ? "web" : "native") field, "
                + "\(original.utf16.count) to \(replacement.utf16.count) characters, \(Int((ContinuousClock.now - start) / .milliseconds(1))) ms"
        )
        switch outcome {
        case .applied: notice = nil
        case .stale: notice = "The text changed, so nothing was replaced."
        case .unverified: notice = "\(appName) changed the text in an unexpected way. Press ⌘Z there to undo."
        case .refused:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(replacement, forType: .string)
            notice = "\(appName) refused the edit. The fix is on your clipboard."
        }
        let message = notice
        if let fresh = await worker.readField(pid: field.pid, app: appName, keeping: field.element) { received(fresh) }
        notice = message
        lastEdit = .now - .seconds(1)
        refresh()
        return outcome == .applied
    }

    // MARK: - Rewriting

    /// The selection if there is one, otherwise the whole text.
    var rewriteTarget: (range: NSRange, text: String)? {
        guard let field else { return nil }
        if let selected = field.selectedText, let range = field.selection,
           selected.split(whereSeparator: \.isWhitespace).count >= 2 { return (range, selected) }
        guard field.text.split(whereSeparator: \.isWhitespace).count >= 2 else { return nil }
        return (NSRange(location: 0, length: field.text.utf16.count), field.text)
    }

    func disableCurrentApp() {
        guard let bundleID else { return }
        settings.disabledApps.insert(bundleID)
    }
}
