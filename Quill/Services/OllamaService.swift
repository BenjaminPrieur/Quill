import Foundation

@MainActor
@Observable
final class OllamaService {
    enum Status: Equatable {
        case unknown
        case available
        case unavailable
        case checking
    }

    private(set) var status: Status = .unknown
    private var healthCheckTask: Task<Void, Never>?

    func startHealthChecks() {
        healthCheckTask?.cancel()
        healthCheckTask = Task {
            while !Task.isCancelled {
                await checkAvailability()
                try? await Task.sleep(for: .seconds(Constants.healthCheckInterval))
            }
        }
    }

    func stopHealthChecks() {
        healthCheckTask?.cancel()
        healthCheckTask = nil
    }

    func checkAvailability() async {
        status = .checking
        let url = Constants.ollamaBaseURL.appendingPathComponent("api/tags")
        var request = URLRequest(url: url)
        request.timeoutInterval = 5

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200 else {
                status = .unavailable
                return
            }

            // Check if the configured model is available
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let models = json["models"] as? [[String: Any]] {
                let modelNames = models.compactMap { $0["name"] as? String }
                let hasModel = modelNames.contains { $0.hasPrefix(Constants.ollamaModel) }
                status = hasModel ? .available : .unavailable
            } else {
                status = .available
            }
        } catch {
            status = .unavailable
        }
    }

    func checkGrammar(text: String) async throws -> [CorrectionResult] {
        let url = Constants.ollamaBaseURL.appendingPathComponent("api/chat")

        // Few-shot examples teach the model the exact output format
        let body: [String: Any] = [
            "model": Constants.ollamaModel,
            "messages": [
                ["role": "system", "content": Constants.grammarSystemPrompt],
                ["role": "user", "content": "Check this text for errors:\n\nI has went to the stor"],
                ["role": "assistant", "content": "{\"corrections\": [{\"original\": \"has went\", \"corrected\": \"went\", \"explanation\": \"Wrong auxiliary\", \"category\": \"grammar\"}, {\"original\": \"stor\", \"corrected\": \"store\", \"explanation\": \"Misspelling\", \"category\": \"spelling\"}]}"],
                ["role": "user", "content": "Check this text for errors:\n\nThe students was happy about there grades"],
                ["role": "assistant", "content": "{\"corrections\": [{\"original\": \"was\", \"corrected\": \"were\", \"explanation\": \"Plural subject needs were\", \"category\": \"grammar\"}, {\"original\": \"there\", \"corrected\": \"their\", \"explanation\": \"Wrong homophone\", \"category\": \"spelling\"}]}"],
                ["role": "user", "content": "Check this text for errors:\n\nIn order to make sure that the process is completed we need to verify"],
                ["role": "assistant", "content": "{\"corrections\": [{\"original\": \"In order to make sure that the process is completed\", \"corrected\": \"To ensure the process is complete\", \"explanation\": \"More concise phrasing\", \"category\": \"rephrase\"}]}"],
                ["role": "user", "content": "Check this text for errors:\n\n\(text)"]
            ],
            "stream": false,
            "format": "json",
            "keep_alive": "10m"
        ]

        let jsonData = try JSONSerialization.data(withJSONObject: body)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = jsonData
        request.timeoutInterval = 60

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw OllamaError.serverError
        }

        let ollamaResponse = try JSONDecoder().decode(OllamaChatResponse.self, from: data)
        let content = ollamaResponse.message.content
        qlog("[Ollama] Raw response: \(content.prefix(200))")

        return try parseCorrections(from: content)
    }

    private func parseCorrections(from content: String) throws -> [CorrectionResult] {
        guard let data = content.data(using: .utf8) else {
            throw OllamaError.invalidResponse
        }

        // Try parsing as the wrapper object first
        if let wrapper = try? JSONDecoder().decode(OllamaCorrectionResponse.self, from: data) {
            return wrapper.corrections
        }

        // Try parsing as a bare array
        if let corrections = try? JSONDecoder().decode([CorrectionResult].self, from: data) {
            return corrections
        }

        throw OllamaError.invalidResponse
    }
}

// MARK: - Ollama API Types

private struct OllamaChatResponse: Codable {
    let model: String
    let message: OllamaMessage
    let done: Bool
}

private struct OllamaMessage: Codable {
    let role: String
    let content: String
}

enum OllamaError: LocalizedError {
    case serverError
    case invalidResponse
    case modelNotAvailable

    var errorDescription: String? {
        switch self {
        case .serverError: "Ollama server returned an error"
        case .invalidResponse: "Could not parse Ollama response"
        case .modelNotAvailable: "Model '\(Constants.ollamaModel)' is not available"
        }
    }
}
