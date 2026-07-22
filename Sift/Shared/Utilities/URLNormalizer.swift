import Foundation

nonisolated enum URLNormalizer {
    /// Lowercases host, strips trailing slash / fragment / common tracking params, and normalizes scheme.
    static func normalize(_ string: String) -> String? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let withScheme: String
        if trimmed.contains("://") {
            withScheme = trimmed
        } else {
            withScheme = "https://\(trimmed)"
        }

        guard var components = URLComponents(string: withScheme) else { return nil }
        components.scheme = (components.scheme ?? "https").lowercased()
        components.host = components.host?.lowercased()
        components.fragment = nil
        components.user = nil
        components.password = nil

        if var path = components.path as String?, path.count > 1, path.hasSuffix("/") {
            path.removeLast()
            components.path = path
        }

        if let items = components.queryItems {
            let tracking: Set<String> = [
                "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content",
                "fbclid", "gclid", "mc_cid", "mc_eid"
            ]
            let filtered = items.filter { item in
                !tracking.contains(item.name.lowercased())
            }
            components.queryItems = filtered.isEmpty ? nil : filtered
        }

        guard let url = components.url else { return nil }
        var result = url.absoluteString
        if result.hasSuffix("/") && (components.path.isEmpty || components.path == "/") {
            // keep root slash as-is for host-only URLs
        } else if result.hasSuffix("/") {
            result.removeLast()
        }
        return result
    }

    static func normalize(_ url: URL) -> String? {
        normalize(url.absoluteString)
    }

    static func hostsMatch(_ lhs: String, _ rhs: String) -> Bool {
        guard
            let a = URLComponents(string: lhs.contains("://") ? lhs : "https://\(lhs)"),
            let b = URLComponents(string: rhs.contains("://") ? rhs : "https://\(rhs)"),
            let hostA = a.host?.lowercased(),
            let hostB = b.host?.lowercased()
        else {
            return false
        }
        return hostA == hostB || hostA.hasSuffix(".\(hostB)") || hostB.hasSuffix(".\(hostA)")
    }
}
