import QuillCore
import SwiftUI

/// The panel behind the widget: review everything, rewrite, or read the tone.
struct AssistantView: View {
    enum Tab: String, CaseIterable { case review = "Review", rewrite = "Rewrite", tone = "Tone" }

    let assistant: WritingAssistant
    let onClose: () -> Void
    @State private var tab = Tab.review

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker("Section", selection: $tab) {
                    ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Menu {
                    Button("Turn off in \(assistant.appName)") { assistant.disableCurrentApp() }
                    Button("Pause for 1 hour") { assistant.settings.pausedUntil = .now + 3_600 }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Close")
            }
            .padding(12)
            Divider()

            Group {
                switch tab {
                case .review: ReviewTab(assistant: assistant)
                case .rewrite: RewriteTab(assistant: assistant, onClose: onClose)
                case .tone: ToneTab(assistant: assistant)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            if let notice = assistant.notice {
                Divider()
                Label(notice, systemImage: "info.circle").font(.caption).padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            footer
        }
        .frame(width: 360, height: 420)
        .clipShape(.rect(cornerRadius: 12))
        .cardBackground()
    }

    private var footer: some View {
        let words = assistant.field?.text.split(whereSeparator: \.isWhitespace).count ?? 0
        return HStack {
            Text("\(words) word\(words == 1 ? "" : "s")")
            Spacer()
            Label("On this Mac only", systemImage: "lock.fill")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

// MARK: - Review

private struct ReviewTab: View {
    let assistant: WritingAssistant

    var body: some View {
        if assistant.suggestions.isEmpty {
            EmptyState(
                symbol: assistant.activity == .checking ? "text.magnifyingglass" : "checkmark.circle.fill",
                title: assistant.activity == .checking ? "Checking…" : "Looks good",
                detail: limitation ?? "No issues found in this text."
            )
        } else {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(assistant.suggestions) { SuggestionRow(suggestion: $0, assistant: assistant) }
                    }
                    .padding(12)
                }
                if assistant.suggestions.filter(\.category.isCorrectness).count > 1 {
                    Divider()
                    Button("Accept all corrections") { Task { await assistant.acceptAll() } }
                        .buttonStyle(.borderedProminent)
                        .padding(10)
                }
            }
        }
    }

    private var limitation: String? {
        if case .unavailable(let reason) = assistant.model.status { return "Spelling only. \(reason)." }
        return assistant.activity == .limited ? "Spelling only: the language model does not support this language." : nil
    }
}

private struct SuggestionRow: View {
    let suggestion: Suggestion
    let assistant: WritingAssistant

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(suggestion.category.swiftUIColor).frame(width: 7, height: 7)
                Text(suggestion.title).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { assistant.dismiss(suggestion) } label: { Image(systemName: "trash").font(.caption) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Dismiss")
            }
            Text("\(Text(suggestion.original).strikethrough().foregroundStyle(.secondary))  \(Text(suggestion.replacements[0]).bold())")
                .fixedSize(horizontal: false, vertical: true)
            Button("Accept") { Task { await assistant.accept(suggestion) } }.controlSize(.small)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 8))
    }
}

// MARK: - Rewrite

private struct RewriteTab: View {
    let assistant: WritingAssistant
    let onClose: () -> Void
    @State private var request = ""
    @State private var source: (range: NSRange, text: String)?
    @State private var result: String?
    @State private var failure: String?
    @State private var task: Task<Void, Never>?

    var body: some View {
        if case .unavailable(let reason) = assistant.model.status {
            EmptyState(symbol: "exclamationmark.triangle", title: "Rewriting is unavailable", detail: reason)
        } else if assistant.rewriteTarget == nil && source == nil {
            EmptyState(symbol: "text.cursor", title: "Nothing to rewrite yet", detail: "Write a few words, or select some text.")
        } else {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(assistant.field?.selectedText == nil ? "Rewrites the whole text" : "Rewrites the selected text")
                .font(.caption).foregroundStyle(.secondary)
            FlowRow {
                ForEach(RewriteStyle.allCases) { style in
                    Button { run { try await model.rewrite($0, style: style, language: language) } } label: { Label(style.label, systemImage: style.symbol) }
                        .controlSize(.small)
                }
            }
            HStack {
                TextField("Or say what to change…", text: $request).textFieldStyle(.roundedBorder).onSubmit(runRequest)
                Button("Go", action: runRequest).disabled(request.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            if task != nil {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity)
            } else if let failure {
                Text(failure).font(.callout).foregroundStyle(.secondary)
            } else if let result {
                ScrollView { Text(result).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                    .padding(10)
                    .background(.primary.opacity(0.05), in: .rect(cornerRadius: 8))
                HStack {
                    Button("Replace") { replace(with: result) }.buttonStyle(.borderedProminent)
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(result, forType: .string)
                    }
                }
            }
        }
        .padding(12)
        .onDisappear { task?.cancel() }
    }

    private var model: WritingModel { assistant.model }

    private var language: String? {
        assistant.rewriteTarget.flatMap { LanguageDetector.detect($0.text, allowed: assistant.settings.languages) }
    }

    private func runRequest() {
        let text = request.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        run { try await model.rewrite($0, request: text, language: language) }
    }

    private func run(_ rewrite: @escaping (String) async throws -> String) {
        guard let target = assistant.rewriteTarget else { return }
        guard target.text.count <= 6_000 else { failure = "That is too long. Select a shorter passage."; return }
        task?.cancel()
        source = target
        result = nil
        failure = nil
        task = Task {
            var output: String?
            do { output = try await rewrite(target.text) } catch { assistant.logModelFailure("Rewriting", error) }
            guard !Task.isCancelled else { return }
            task = nil
            if let output, !output.isEmpty {
                // Showing the same text back looks like nothing happened.
                if output == target.text.trimmingCharacters(in: .whitespacesAndNewlines) {
                    failure = "Nothing to change here. Try another style."
                } else {
                    result = output
                }
            } else {
                failure = "That did not work. Try another option."
            }
        }
    }

    private func replace(with text: String) {
        guard let source else { return }
        Task {
            // Stays open when the edit fails, to show why.
            if await assistant.apply(source.range, original: source.text, replacement: text) { onClose() }
        }
    }
}

// MARK: - Tone

private struct ToneTab: View {
    let assistant: WritingAssistant
    @State private var reading: ToneReading?
    @State private var failed = false

    var body: some View {
        Group {
            if case .unavailable(let reason) = assistant.model.status {
                EmptyState(symbol: "exclamationmark.triangle", title: "Tone is unavailable", detail: reason)
            } else if text.split(whereSeparator: \.isWhitespace).count < 6 {
                EmptyState(symbol: "face.dashed", title: "Too short to tell", detail: "Write a little more to see how it sounds.")
            } else if let reading {
                VStack(spacing: 8) {
                    Text(reading.emoji.prefix(1)).font(.system(size: 44))
                    Text(reading.tone.capitalized).font(.title3.bold())
                    Text(reading.impression).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(24)
                .frame(maxHeight: .infinity)
            } else if failed {
                EmptyState(symbol: "face.dashed", title: "No reading", detail: "The tone of this text could not be determined.")
            } else {
                ProgressView().frame(maxHeight: .infinity)
            }
        }
        .task(id: text) {
            reading = nil
            failed = false
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, text.split(whereSeparator: \.isWhitespace).count >= 6 else { return }
            var result: ToneReading?
            do { result = try await assistant.model.tone(of: text) } catch { assistant.logModelFailure("Reading the tone", error) }
            guard !Task.isCancelled else { return }
            reading = result
            failed = result == nil
        }
    }

    private var text: String { assistant.field?.text ?? "" }
}

private struct EmptyState: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 34)).foregroundStyle(.tint)
            Text(title).font(.headline)
            Text(detail).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#if DEBUG
#Preview("Cards") {
    let samples = [
        Suggestion(range: NSRange(location: 0, length: 4), original: "stor", replacements: ["store", "star", "stir"],
                   category: .spelling, title: "Correct your spelling", source: .model),
        Suggestion(range: NSRange(location: 0, length: 7), original: "the the", replacements: ["the"],
                   category: .grammar, title: "Remove the repeated word", source: .model),
        Suggestion(range: NSRange(location: 0, length: 9), original: "In order to", replacements: ["To ensure the process is complete, we need to verify it."],
                   category: .rephrase, title: "Make this sentence clearer", source: .model)
    ]
    VStack(spacing: 0) {
        ForEach(samples) { SuggestionCard(suggestion: $0, onAccept: { _ in }, onDismiss: {}, onLearn: {}) }
        AssistantView(assistant: WritingAssistant(settings: SettingsStore(), history: HistoryStore()), onClose: {})
    }
    .padding()
    .background(.white)
}
#endif
