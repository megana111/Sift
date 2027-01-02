import Foundation

/// A cloud AI service Sift can use. The user picks one and supplies their own key.
nonisolated enum AIProvider: String, CaseIterable, Identifiable, Sendable {
    case claude
    case openAI

    struct Model: Identifiable, Hashable, Sendable {
        let id: String
        let name: String
    }

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: return "Claude"
        case .openAI: return "OpenAI"
        }
    }

    /// Who receives the data, for privacy wording.
    var companyName: String {
        switch self {
        case .claude: return "Anthropic"
        case .openAI: return "OpenAI"
        }
    }

    var keychainKey: KeychainKey {
        switch self {
        case .claude: return .anthropicAPIKey
        case .openAI: return .openaiAPIKey
        }
    }

    var keyFieldLabel: String { "\(displayName) API key" }

    /// First one is the default.
    var models: [Model] {
        switch self {
        case .claude:
            return [
                Model(id: "claude-opus-5-6", name: "Opus 5.6 (most capable)"),
                Model(id: "claude-sonnet-5-6", name: "Sonnet 5.6"),
                Model(id: "claude-haiku-5-5", name: "Haiku 5.5 (lowest cost)")
            ]
        case .openAI:
            return ["gpt-4o-mini", "gpt-4o", "gpt-4.1-mini", "gpt-4.1"].map { Model(id: $0, name: $0) }
        }
    }

    var privacyNote: String {
        "OCR runs on your device. With a \(displayName) API key and OCR-only mode off, the text and links from each import are sent to \(companyName), plus the image if “Upload images to AI” is on in Settings. In OCR-only mode, nothing is sent."
    }

    /// Lists models, which checks the key without running one.
    func keyCheckRequest(key: String) -> URLRequest {
        var request: URLRequest
        switch self {
        case .claude:
            request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models")!)
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue(ClaudeProcessingService.apiVersion, forHTTPHeaderField: "anthropic-version")
        case .openAI:
            request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        request.timeoutInterval = 20
        return request
    }
}
