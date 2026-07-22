import Foundation

enum AIJSONParsing {
    private static let log = SiftLogger.ai

    /// Strips markdown fences and extracts the outermost JSON object/array.
    static func extractionData(from content: String) throws -> Data {
        var text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            text = text.replacingOccurrences(
                of: #"^```(?:json)?\s*"#,
                with: "",
                options: .regularExpression
            )
            text = text.replacingOccurrences(
                of: #"\s*```$"#,
                with: "",
                options: .regularExpression
            )
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if let data = text.data(using: .utf8),
           (try? JSONSerialization.jsonObject(with: data)) != nil {
            return data
        }

        if let start = text.firstIndex(of: "{"),
           let end = text.lastIndex(of: "}"),
           start < end {
            let slice = String(text[start...end])
            if let data = slice.data(using: .utf8),
               (try? JSONSerialization.jsonObject(with: data)) != nil {
                return data
            }
        }

        log.error("Unable to locate JSON payload in model content")
        throw AIProcessingError.malformedResponse("no json object")
    }

    static func decodeExtraction(from content: String) throws -> AIExtractionResponse {
        let data = try extractionData(from: content)
        do {
            return try JSONDecoder().decode(AIExtractionResponse.self, from: data)
        } catch {
            log.error("Extraction JSON decode failed", error: error)
            throw AIProcessingError.malformedResponse("extraction json")
        }
    }
}

enum FlexibleJSON {
    static func string<K: CodingKey>(
        from container: KeyedDecodingContainer<K>,
        forKey key: K
    ) -> String? {
        if let value = try? container.decode(String.self, forKey: key) {
            return value
        }
        if let value = try? container.decode(Int.self, forKey: key) {
            return String(value)
        }
        if let value = try? container.decode(Double.self, forKey: key) {
            return String(value)
        }
        if let value = try? container.decode(Bool.self, forKey: key) {
            return value ? "true" : "false"
        }
        return nil
    }

    static func bool<K: CodingKey>(
        from container: KeyedDecodingContainer<K>,
        forKey key: K,
        default defaultValue: Bool? = nil
    ) -> Bool? {
        if let value = try? container.decode(Bool.self, forKey: key) {
            return value
        }
        if let value = try? container.decode(Int.self, forKey: key) {
            return value != 0
        }
        if let value = try? container.decode(String.self, forKey: key) {
            switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "yes", "1": return true
            case "false", "no", "0": return false
            default: break
            }
        }
        return defaultValue
    }

    static func double<K: CodingKey>(
        from container: KeyedDecodingContainer<K>,
        forKey key: K,
        default defaultValue: Double? = nil
    ) -> Double? {
        if let value = try? container.decode(Double.self, forKey: key) {
            return value
        }
        if let value = try? container.decode(Int.self, forKey: key) {
            return Double(value)
        }
        if let value = try? container.decode(String.self, forKey: key) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if let parsed = Double(trimmed) {
                return parsed
            }
            switch trimmed.lowercased() {
            case "high": return 0.9
            case "medium", "med": return 0.6
            case "low": return 0.3
            default: break
            }
        }
        return defaultValue
    }

    static func stringArray<K: CodingKey>(
        from container: KeyedDecodingContainer<K>,
        forKey key: K
    ) -> [String]? {
        if let values = try? container.decode([String].self, forKey: key) {
            return values
        }
        if let value = try? container.decode(String.self, forKey: key) {
            let parts = value
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            return parts.isEmpty ? [value] : parts
        }
        return nil
    }
}

/// Decodes an array, skipping elements that fail individually.
struct LossyDecodableArray<Element: Decodable>: Decodable {
    var elements: [Element]

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var elements: [Element] = []
        while !container.isAtEnd {
            do {
                let element = try container.decode(Element.self)
                elements.append(element)
            } catch {
                // Consume the bad element so decoding can continue.
                _ = try? container.decode(DiscardedJSONValue.self)
            }
        }
        self.elements = elements
    }
}

/// Accepts any JSON value so a failed array element can be skipped.
private enum DiscardedJSONValue: Decodable {
    case value

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .value
            return
        }
        if (try? container.decode(Bool.self)) != nil
            || (try? container.decode(Int.self)) != nil
            || (try? container.decode(Double.self)) != nil
            || (try? container.decode(String.self)) != nil
            || (try? container.decode([DiscardedJSONValue].self)) != nil
            || (try? container.decode([String: DiscardedJSONValue].self)) != nil {
            self = .value
            return
        }
        self = .value
    }
}
