import AppKit
import Foundation
import SwiftData

@MainActor
@Observable
final class GrammarCheckService {
    private(set) var corrections: [CorrectionResult] = []
    private(set) var isChecking = false
    private(set) var lastError: String?

    private let accessibilityService: AccessibilityService
    private let ollamaService: OllamaService
    private let modelContext: ModelContext
    var overlayController: ErrorOverlayController?

    private var lastCheckedText = ""
    private var currentCheckTask: Task<Void, Never>?
    var isEnabled = true

    init(
        accessibilityService: AccessibilityService,
        ollamaService: OllamaService,
        modelContext: ModelContext
    ) {
        self.accessibilityService = accessibilityService
        self.ollamaService = ollamaService
        self.modelContext = modelContext
    }

    func start() {
        accessibilityService.onTextStabilized = { [weak self] text, app in
            guard let self, self.isEnabled else { return }
            let snapshot = self.accessibilityService.lastSnapshot
            // Cancel any in-flight check before starting a new one
            self.currentCheckTask?.cancel()
            self.currentCheckTask = Task { @MainActor in
                await self.check(text: text, sourceApp: app, snapshot: snapshot)
            }
        }
        accessibilityService.startMonitoring()
    }

    func stop() {
        accessibilityService.stopMonitoring()
    }

    func checkManually(text: String) async {
        await check(text: text, sourceApp: "Manual", snapshot: nil)
    }

    /// Force-check the currently focused text field
    func checkCurrentText() async {
        qlog("[Check] Manual 'Check Now' triggered")
        // Note: when user clicks menu, focus has moved away from the text field.
        // Use the last saved snapshot instead.
        let snapshot = accessibilityService.lastSnapshot
        let text = snapshot?.fullText ?? ""
        qlog("[Check] Using saved snapshot, text (\(text.count) chars): '\(text.prefix(80))'")

        guard !text.isEmpty else {
            lastError = "No text found — type in a text field first"
            return
        }

        lastCheckedText = ""
        let appName = NSWorkspace.shared.frontmostApplication?.localizedName ?? "Unknown"
        await check(text: text, sourceApp: appName, snapshot: snapshot)
    }

    private func check(text: String, sourceApp: String, snapshot: TextElementSnapshot?) async {
        guard text.count >= Constants.minimumTextLength else {
            qlog("[Check] Text too short (\(text.count) chars)")
            return
        }
        guard text != lastCheckedText else {
            qlog("[Check] Text unchanged, skipping")
            return
        }
        guard ollamaService.status == .available else {
            qlog("[Check] Ollama not available (status: \(ollamaService.status))")
            lastError = "Ollama is not available"
            return
        }

        qlog("[Check] Calling Ollama for '\(text.prefix(60))...'")
        lastCheckedText = text
        isChecking = true
        lastError = nil

        // Don't clear highlights yet — wait until new results arrive

        var attempts = 0
        while attempts < Constants.maxRetries {
            guard !Task.isCancelled else {
                qlog("[Check] Cancelled (new text arrived)")
                isChecking = false
                return
            }
            do {
                let results = try await ollamaService.checkGrammar(text: text)

                // Check cancellation after the await — newer text may have arrived
                guard !Task.isCancelled else {
                    qlog("[Check] Cancelled after Ollama response")
                    isChecking = false
                    return
                }

                qlog("[Check] Got \(results.count) corrections")
                corrections = results
                persistCorrections(results, sourceApp: sourceApp)

                // Now replace old highlights with new ones
                overlayController?.clearHighlights()
                if !results.isEmpty {
                    overlayController?.updateHighlights(
                        corrections: results,
                        snapshot: snapshot,
                        accessibilityService: accessibilityService
                    )
                }

                isChecking = false
                return
            } catch {
                if Task.isCancelled {
                    qlog("[Check] Cancelled during retry")
                    isChecking = false
                    return
                }
                attempts += 1
                qlog("[Check] Attempt \(attempts) failed: \(error)")
                if attempts >= Constants.maxRetries {
                    lastError = error.localizedDescription
                }
            }
        }

        isChecking = false
    }

    private func persistCorrections(_ corrections: [CorrectionResult], sourceApp: String) {
        for correction in corrections {
            let error = GrammarError(
                originalText: correction.original,
                correctedText: correction.corrected,
                explanation: correction.explanation,
                category: correction.category,
                sourceApp: sourceApp
            )
            modelContext.insert(error)
        }
        try? modelContext.save()
    }

    func dismissCorrection(id: UUID) {
        corrections.removeAll { $0.id == id }
    }
}
