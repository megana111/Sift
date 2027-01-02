import Testing
import Foundation
@testable import Sift

/// Plays back canned replies and records what was sent. No test here contacts Anthropic.
private actor FakeClaude {
    private var replies: [(Int, String)]
    private(set) var requests: [URLRequest] = []

    init(_ replies: [(Int, String)]) { self.replies = replies }

    func respond(to request: URLRequest) throws -> (Data, URLResponse) {
        requests.append(request)
        guard !replies.isEmpty else { throw URLError(.notConnectedToInternet) }
        let (status, body) = replies.removeFirst()
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

struct ClaudeExtractionTests {
    private func service(
        _ fake: FakeClaude, model: String = "claude-opus-5-6", uploadImages: Bool = true, key: String? = "test-key"
    ) -> ClaudeProcessingService {
        ClaudeProcessingService(
            apiKeyProvider: { key },
            model: model,
            uploadImages: uploadImages,
            retryDelayNanoseconds: 0,
            transport: { try await fake.respond(to: $0) }
        )
    }

    private func reply(_ extraction: String, stopReason: String = "end_turn") throws -> String {
        let body: [String: Any] = [
            "type": "message", "stop_reason": stopReason,
            "content": [["type": "thinking", "thinking": ""], ["type": "text", "text": extraction]]
        ]
        return String(decoding: try JSONSerialization.data(withJSONObject: body), as: UTF8.self)
    }

    private let oneItem = """
    {"source_summary":"Grant","contains_actionable_information":true,"items":[{"title":"Apply for the Garden Club grant",\
    "category":"application","summary_text":"Up to $500.","priority":"high","confidence":0.9,"due_date":"2027-01-20"}]}
    """

    private let input = ProcessingInput(
        ocrText: "Applications due January 20",
        imageData: Data([1, 2, 3]),
        sourceType: .screenshot,
        timezone: TimeZone(identifier: "America/New_York")!,
        currentDate: ISO8601DateFormatter().date(from: "2027-01-02T02:30:00Z")!
    )

    private func body(_ request: URLRequest) throws -> [String: Any] {
        let data = try #require(request.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func sendsImageTextAndSchemaThenReadsItems() async throws {
        let fake = FakeClaude([(200, try reply(oneItem))])
        let result = try await service(fake).analyze(input: input)
        #expect(result.items.map(\.title) == ["Apply for the Garden Club grant"])
        #expect(result.items[0].resolvedCategory == .application)
        #expect(result.items[0].dueDate == "2027-01-20")

        let request = try #require(await fake.requests.first)
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "test-key")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        #expect(request.value(forHTTPHeaderField: "anthropic-beta") == "server-side-fallback-2026-07-01")
        let body = try body(request)
        #expect(body["model"] as? String == "claude-opus-5-6")
        #expect(body["fallbacks"] as? String == "default")
        let messages = try #require(body["messages"] as? [[String: Any]])
        let content = try #require(messages[0]["content"] as? [[String: Any]])
        #expect(content.map { $0["type"] as? String } == ["image", "text"])
        // The evening of January 1 in New York, though it is already January 2 in UTC.
        let text = try #require(content[1]["text"] as? String)
        #expect(text.contains("Friday 2027-01-01T21:30:00-05:00"))
        #expect(text.contains("Applications due January 20"))
    }

    @Test func imageStaysOnDeviceWhenUploadsAreOff() async throws {
        let fake = FakeClaude([(200, try reply(oneItem))])
        _ = try await service(fake, uploadImages: false).analyze(input: input)
        let sent = try #require(await fake.requests.first?.httpBody)
        #expect(!String(decoding: sent, as: UTF8.self).contains("base64"))
    }

    @Test func haikuGetsNoFallback() async throws {
        let fake = FakeClaude([(200, try reply(oneItem))])
        _ = try await service(fake, model: "claude-haiku-5-5").analyze(input: input)
        let request = try #require(await fake.requests.first)
        #expect(request.value(forHTTPHeaderField: "anthropic-beta") == nil)
        #expect(try body(request)["fallbacks"] == nil)
    }

    /// Every schema field must be one Sift reads, and every object must be closed, or the API rejects it.
    @Test func schemaMatchesWhatSiftReads() throws {
        let schema = ClaudeProcessingService.schema
        #expect(schema["additionalProperties"] as? Bool == false)
        let properties = try #require(schema["properties"] as? [String: Any])
        let items = try #require(properties["items"] as? [String: Any])
        let item = try #require(items["items"] as? [String: Any])
        #expect(item["additionalProperties"] as? Bool == false)
        let fields = try #require(item["properties"] as? [String: Any])
        for name in fields.keys {
            #expect(AIExtractedItem.CodingKeys(rawValue: name) != nil, "\(name) is never read")
        }
        for name in try #require(item["required"] as? [String]) {
            #expect(fields[name] != nil)
        }
    }

    @Test(arguments: [
        (401, "{}", AIProcessingError.invalidAPIKey),
        (429, "{}", .rateLimited),
        (400, #"{"error":{"message":"Your credit balance is too low to access the Anthropic API."}}"#, .outOfCredits),
        (402, "{}", .outOfCredits),
        (404, #"{"error":{"message":"model not found"}}"#, .rejected("model not found"))
    ])
    func permanentErrorsAreNotRetried(status: Int, body: String, expected: AIProcessingError) async throws {
        let fake = FakeClaude([(status, body), (200, try reply(oneItem))])
        await #expect(throws: expected) { try await service(fake).analyze(input: input) }
        #expect(await fake.requests.count == 1)
    }

    @Test func overloadIsRetried() async throws {
        let fake = FakeClaude([(529, "{}"), (500, "{}"), (200, try reply(oneItem))])
        #expect(try await service(fake).analyze(input: input).items.count == 1)
    }

    @Test func refusalIsReported() async throws {
        let fake = FakeClaude([(200, try reply("", stopReason: "refusal"))])
        await #expect(throws: AIProcessingError.declined) { try await service(fake).analyze(input: input) }
    }

    @Test func cutShortReplyIsDiscardedAndRetriedOnce() async throws {
        let bad = try reply(oneItem, stopReason: "max_tokens")
        let fake = FakeClaude([(200, bad), (200, bad), (200, try reply(oneItem))])
        await #expect(throws: AIProcessingError.malformedResponse("max_tokens")) {
            try await service(fake).analyze(input: input)
        }
        #expect(await fake.requests.count == 2)
    }

    @Test func missingKeySendsNothing() async throws {
        let fake = FakeClaude([])
        await #expect(throws: AIProcessingError.missingAPIKey) { try await service(fake, key: nil).analyze(input: input) }
        #expect(await fake.requests.isEmpty)
    }
}

@MainActor
struct AIProviderChoiceTests {
    private func makeSettings() throws -> SettingsStore {
        SettingsStore(defaults: try #require(UserDefaults(suiteName: "sift.tests.\(UUID().uuidString)")))
    }

    @Test func usesOnlyTheChosenProvider() async throws {
        let settings = try makeSettings()
        let keychain = InMemoryKeychain()
        try await keychain.save("test", for: .openaiAPIKey)

        // Claude is chosen but has no key: stay on the device rather than send data to OpenAI.
        settings.aiProvider = .claude
        #expect(await AppEnvironment.makeAIService(settings: settings, keychain: keychain) is OCROnlyProcessingService)
        settings.aiProvider = .openAI
        #expect(await AppEnvironment.makeAIService(settings: settings, keychain: keychain) is OpenAIProcessingService)

        try await keychain.save("test", for: .anthropicAPIKey)
        settings.aiProvider = .claude
        #expect(await AppEnvironment.makeAIService(settings: settings, keychain: keychain) is ClaudeProcessingService)
        settings.ocrOnlyMode = true
        #expect(await AppEnvironment.makeAIService(settings: settings, keychain: keychain) is OCROnlyProcessingService)
    }

    @Test func remembersChoicesAndReplacesRetiredModels() throws {
        let defaults = try #require(UserDefaults(suiteName: "sift.tests.\(UUID().uuidString)"))
        let first = SettingsStore(defaults: defaults)
        #expect(first.aiProvider == .claude)
        #expect(!first.hasChosenAIProvider)
        #expect(first.claudeModel == "claude-opus-5-6")
        first.aiProvider = .openAI
        first.claudeModel = "claude-haiku-5-5"

        let second = SettingsStore(defaults: defaults)
        #expect(second.aiProvider == .openAI)
        #expect(second.claudeModel == "claude-haiku-5-5")
        second.claudeModel = "claude-retired"
        #expect(SettingsStore(defaults: defaults).claudeModel == "claude-opus-5-6")
    }

    @Test func keyGoesOnlyToItsOwnProvider() {
        let claude = AIProvider.claude.keyCheckRequest(key: "a")
        #expect(claude.url?.host() == "api.anthropic.com")
        #expect(claude.value(forHTTPHeaderField: "x-api-key") == "a")
        let openAI = AIProvider.openAI.keyCheckRequest(key: "b")
        #expect(openAI.url?.host() == "api.openai.com")
        #expect(openAI.value(forHTTPHeaderField: "Authorization") == "Bearer b")
    }
}
