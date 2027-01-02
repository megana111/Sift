import Foundation

protocol AIProcessingService: Sendable {
    func analyze(input: ProcessingInput) async throws -> AIExtractionResponse
}

enum AIProcessingError: Error, LocalizedError, Sendable, Equatable {
    case missingAPIKey
    case invalidAPIKey
    case rateLimited
    case networkUnavailable
    case malformedResponse(String)
    case serverError(Int)
    case cancelled
    case emptyInput
    case outOfCredits
    case declined
    case rejected(String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey: return "Add an API key in Settings, or use OCR-only mode."
        case .invalidAPIKey: return "The API key is invalid. Check it in Settings."
        case .rateLimited: return "AI rate limit reached. Try again shortly."
        case .networkUnavailable: return "Network unavailable."
        case .malformedResponse: return "The AI response could not be understood. You can retry."
        case .serverError(let code): return "AI provider error (\(code))."
        case .cancelled: return "Processing was cancelled."
        case .emptyInput: return "Nothing to analyze."
        case .outOfCredits: return "Your AI account is out of credits. Add some, then retry."
        case .declined: return "The AI declined to process this item. OCR-only mode still works."
        case .rejected(let message): return "The AI provider rejected the request: \(message)"
        }
    }
}
