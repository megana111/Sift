import Foundation

struct OpenAIProcessingService: AIProcessingService {
    var apiKeyProvider: @Sendable () async throws -> String?
    var model: String
    var uploadImages: Bool
    var session: URLSession
    var maxAttempts: Int
    var baseBackoffNanoseconds: UInt64

    private let log = SiftLogger.ai

    init(
        apiKeyProvider: @escaping @Sendable () async throws -> String? = {
            try await KeychainStore.shared.load(.openaiAPIKey)
        },
        model: String = "gpt-4o-mini",
        uploadImages: Bool = true,
        session: URLSession = .shared,
        maxAttempts: Int = 5,
        baseBackoffNanoseconds: UInt64 = 1_500_000_000
    ) {
        self.apiKeyProvider = apiKeyProvider
        self.model = model
        self.uploadImages = uploadImages
        self.session = session
        self.maxAttempts = max(1, maxAttempts)
        self.baseBackoffNanoseconds = baseBackoffNanoseconds
    }

    func analyze(input: ProcessingInput) async throws -> AIExtractionResponse {
        guard let apiKey = try await apiKeyProvider(), !apiKey.isEmpty else {
            throw AIProcessingError.missingAPIKey
        }

        let trimmedOCR = input.ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
        let truncatedOCR = trimmedOCR.count > 10_000
            ? String(trimmedOCR.prefix(10_000)) + "\n…[truncated]"
            : trimmedOCR

        guard !truncatedOCR.isEmpty || input.imageData != nil || input.originalURLString != nil else {
            throw AIProcessingError.emptyInput
        }

        var lastError: AIProcessingError = .networkUnavailable
        for attempt in 1...maxAttempts {
            do {
                return try await performRequest(
                    apiKey: apiKey,
                    input: input,
                    ocrText: truncatedOCR,
                    attempt: attempt
                )
            } catch let error as AIProcessingError {
                lastError = error
                switch error {
                case .rateLimited, .serverError, .networkUnavailable, .malformedResponse:
                    if attempt == maxAttempts { break }
                    let delay = backoffNanoseconds(for: attempt, error: error)
                    log.info("AI attempt \(attempt) failed (\(error.localizedDescription)); retrying")
                    try await Task.sleep(nanoseconds: delay)
                    continue
                default:
                    throw error
                }
            }
        }
        throw lastError
    }

    private func performRequest(
        apiKey: String,
        input: ProcessingInput,
        ocrText: String,
        attempt: Int
    ) async throws -> AIExtractionResponse {
        var userContent: [[String: Any]] = [
            [
                "type": "text",
                "text": userPrompt(for: input, ocrText: ocrText)
            ]
        ]

        // On later retries after malformed/rate-limit pressure, drop the image to shrink tokens.
        let includeImage = uploadImages && input.imageData != nil && attempt <= 3
        if includeImage, let imageData = input.imageData {
            let b64 = imageData.base64EncodedString()
            userContent.append([
                "type": "image_url",
                "image_url": [
                    "url": "data:image/jpeg;base64,\(b64)",
                    "detail": "low"
                ]
            ])
        }

        let body: [String: Any] = [
            "model": model,
            "temperature": 0.1,
            "max_tokens": 4096,
            "response_format": ["type": "json_object"],
            "messages": [
                ["role": "system", "content": Self.systemPrompt],
                ["role": "user", "content": userContent]
            ]
        ]

        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 120
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw AIProcessingError.cancelled
        } catch {
            throw AIProcessingError.networkUnavailable
        }

        guard let http = response as? HTTPURLResponse else {
            throw AIProcessingError.networkUnavailable
        }

        switch http.statusCode {
        case 200:
            break
        case 401:
            throw AIProcessingError.invalidAPIKey
        case 429:
            throw AIProcessingError.rateLimited
        case 500, 502, 503, 504:
            throw AIProcessingError.serverError(http.statusCode)
        default:
            throw AIProcessingError.serverError(http.statusCode)
        }

        struct ChatResponse: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String? }
                let message: Message
                let finishReason: String?

                enum CodingKeys: String, CodingKey {
                    case message
                    case finishReason = "finish_reason"
                }
            }
            let choices: [Choice]
        }

        let decoded: ChatResponse
        do {
            decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
        } catch {
            throw AIProcessingError.malformedResponse("chat envelope")
        }

        guard let content = decoded.choices.first?.message.content?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !content.isEmpty else {
            throw AIProcessingError.malformedResponse("empty content")
        }

        if decoded.choices.first?.finishReason == "length" {
            log.error("AI response truncated (finish_reason=length)")
            // Still try to parse; if it fails, retry path will drop image / backoff.
        }

        let extraction = try AIJSONParsing.decodeExtraction(from: content)
        return AIResponseValidator.validate(extraction)
    }

    private func backoffNanoseconds(for attempt: Int, error: AIProcessingError) -> UInt64 {
        let multiplier: UInt64
        switch error {
        case .rateLimited:
            multiplier = UInt64(1 << min(attempt, 4)) // 2, 4, 8, 16…
            return baseBackoffNanoseconds * multiplier
        case .malformedResponse:
            return baseBackoffNanoseconds
        default:
            multiplier = UInt64(attempt)
            return baseBackoffNanoseconds * multiplier
        }
    }

    private func userPrompt(for input: ProcessingInput, ocrText: String) -> String {
        let tz = input.timezone.identifier
        let date = DateFormatters.iso8601String(from: input.currentDate)
        var parts = [
            "Current date: \(date)",
            "Timezone: \(tz)",
            "Source type: \(input.sourceType.rawValue)",
            "OCR text:\n\(ocrText)"
        ]
        if let url = input.originalURLString {
            parts.append("Original URL: \(url)")
        }
        if !input.detectedURLs.isEmpty {
            parts.append("Detected URLs: \(input.detectedURLs.joined(separator: ", "))")
        }
        return parts.joined(separator: "\n\n")
    }

    static let systemPrompt = """
    You are an information extraction system for a personal organization app.

    Analyze the source material and extract useful, actionable, or reference-worthy items.

    A single source may contain zero, one, or multiple distinct items.

    Supported categories (use exactly these strings):
    - application
    - event
    - place
    - product
    - content
    - task

    Do not invent facts.
    Preserve uncertainty.
    When a deadline is explicit, extract it.
    When a deadline is relative, infer a date only when enough context exists. Mark it as inferred and require user confirmation.
    When a source lacks an official URL, generate a precise search query instead of inventing a URL.
    Distinguish the original source URL from an official organization or application URL.
    Do not treat every sentence as a task.

    Return ONLY a single JSON object (no markdown) with this shape:
    {
      "source_summary": "string",
      "contains_actionable_information": true,
      "items": [
        {
          "title": "string",
          "category": "task",
          "summary_text": "string",
          "confidence": 0.0,
          "priority": "medium",
          "proposed_status": "todo"
        }
      ]
    }

    Rules for fields:
    - confidence must be a number from 0 to 1 (never omit it; use 0.5 if unsure).
    - category must be one of the supported values.
    - items may be an empty array.
    - Prefer fewer high-quality items over many weak ones.
    Optional item fields: due_date, due_date_text, due_date_is_inferred, date_confidence, event_start_date, event_end_date, location_name, address, organization_name, cost_text, eligibility_text, estimated_effort_text, original_source_url, official_url, suggested_search_query, suggested_collection_names, evidence_text, requires_date_confirmation, requires_link_confirmation, reasoning_summary.
    """
}
