import AppKit
import Foundation

@MainActor
@Observable
final class CorrectionPanelViewModel {
    let grammarCheckService: GrammarCheckService
    let ollamaService: OllamaService

    var corrections: [CorrectionResult] { grammarCheckService.corrections }
    var isChecking: Bool { grammarCheckService.isChecking }
    var lastError: String? { grammarCheckService.lastError }
    var ollamaStatus: OllamaService.Status { ollamaService.status }

    init(grammarCheckService: GrammarCheckService, ollamaService: OllamaService) {
        self.grammarCheckService = grammarCheckService
        self.ollamaService = ollamaService
    }

    func copyCorrection(_ correction: CorrectionResult) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(correction.corrected, forType: .string)
    }

    func acceptCorrection(_ correction: CorrectionResult) {
        copyCorrection(correction)
        // Mark the corresponding persisted error as accepted
        // This is best-effort; the GrammarCheckService persists on check
    }

    func dismissCorrection(_ correction: CorrectionResult) {
        grammarCheckService.dismissCorrection(id: correction.id)
    }
}
