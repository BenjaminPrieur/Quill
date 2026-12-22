import Foundation

enum Constants {
    // Monitoring thresholds
    static let latencyWarningMs = 4_000
    static let latencyP95WarningMs = 8_000
    static let acceptanceRateWarning = 0.30
    static let minimumSamplesForAlert = 10
}
