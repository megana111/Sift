import Foundation

nonisolated struct SearchResult: Identifiable, Sendable, Hashable {
    var id: String { url }
    var title: String
    var url: String
    var snippet: String?
    var rankScore: Double
}

protocol WebSearchService: Sendable {
    func search(query: String, organizationHint: String?) async throws -> [SearchResult]
}

nonisolated struct DisabledWebSearchService: WebSearchService {
    func search(query: String, organizationHint: String?) async throws -> [SearchResult] {
        throw WebSearchError.disabled
    }
}

nonisolated enum WebSearchError: Error, LocalizedError, Sendable {
    case invalidEndpoint
    case network
    case malformedResponse
    case disabled

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint: return "Search endpoint is invalid."
        case .network: return "Search network error."
        case .malformedResponse: return "Search response was malformed."
        case .disabled: return "Official-link search isn't available in this version yet."
        }
    }
}

/// Hits a user-configured HTTP endpoint when a search API key is present.
/// Expected JSON: `{ "results": [ { "title": "...", "url": "...", "snippet": "..." } ] }`
nonisolated struct ConfigurableURLSearchService: WebSearchService {
    var endpointProvider: @Sendable () async -> URL?
    var apiKeyProvider: @Sendable () async -> String?
    var isDisabled: @Sendable () -> Bool
    var session: URLSession

    private let log = SiftLogger.search

    init(
        endpointProvider: @escaping @Sendable () async -> URL? = {
            // Default placeholder endpoint; Settings can override via custom URL later.
            URL(string: "https://api.example.com/search")
        },
        apiKeyProvider: @escaping @Sendable () async -> String? = {
            try? await KeychainStore.shared.load(.searchAPIKey)
        },
        isDisabled: @escaping @Sendable () -> Bool = { true },
        session: URLSession = .shared
    ) {
        self.endpointProvider = endpointProvider
        self.apiKeyProvider = apiKeyProvider
        self.isDisabled = isDisabled
        self.session = session
    }

    func search(query: String, organizationHint: String?) async throws -> [SearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if isDisabled() { return [] }

        guard let apiKey = await apiKeyProvider(), !apiKey.isEmpty else {
            return []
        }
        guard let endpoint = await endpointProvider() else {
            return []
        }
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "q", value: trimmed),
            URLQueryItem(name: "num", value: "8")
        ]
        guard let url = components?.url ?? Optional(endpoint) else {
            throw WebSearchError.invalidEndpoint
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            log.error("Search request failed", error: error)
            throw WebSearchError.network
        }

        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw WebSearchError.network
        }

        let parsed = try parseResults(from: data)
        return rank(parsed, query: trimmed, organizationHint: organizationHint)
    }

    private func parseResults(from data: Data) throws -> [SearchResult] {
        struct Envelope: Decodable {
            struct Item: Decodable {
                var title: String?
                var url: String?
                var link: String?
                var snippet: String?
            }
            var results: [Item]?
            var items: [Item]?
        }

        do {
            let envelope = try JSONDecoder().decode(Envelope.self, from: data)
            let items = envelope.results ?? envelope.items ?? []
            return items.compactMap { item in
                let urlString = item.url ?? item.link
                guard let urlString, !urlString.isEmpty else { return nil }
                return SearchResult(
                    title: item.title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? urlString,
                    url: URLNormalizer.normalize(urlString) ?? urlString,
                    snippet: item.snippet,
                    rankScore: 0
                )
            }
        } catch {
            throw WebSearchError.malformedResponse
        }
    }

    func rank(_ results: [SearchResult], query: String, organizationHint: String?) -> [SearchResult] {
        let org = organizationHint?.lowercased() ?? ""
        let queryTokens = query.lowercased().split(separator: " ").map(String.init)

        return results.map { result in
            var score = 0.0
            let host = URL(string: result.url)?.host?.lowercased() ?? ""
            if host.hasSuffix(".gov") || host.contains(".gov.") { score += 5 }
            if host.hasSuffix(".edu") || host.contains(".edu.") { score += 4 }
            if host.hasSuffix(".org") { score += 2 }
            if !org.isEmpty, host.contains(org.replacingOccurrences(of: " ", with: "")) {
                score += 3
            }
            for token in queryTokens where token.count > 2 {
                if host.contains(token) { score += 0.5 }
                if result.title.lowercased().contains(token) { score += 0.25 }
            }
            var copy = result
            copy.rankScore = score
            return copy
        }
        .sorted { $0.rankScore > $1.rankScore }
    }
}

private extension String {
    var nilIfEmpty: String? {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self
    }
}
