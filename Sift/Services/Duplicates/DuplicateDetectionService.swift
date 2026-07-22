import Foundation

nonisolated struct DuplicateCandidate: Sendable, Equatable {
    var id: UUID
    var contentHash: String?
    var originalURLString: String?
    var ocrText: String?

    @MainActor
    init(from source: SourceItem) {
        id = source.id
        contentHash = source.contentHash
        originalURLString = source.originalURLString
        ocrText = source.extractedOCRText ?? source.originalText
    }

    init(id: UUID, contentHash: String?, originalURLString: String?, ocrText: String?) {
        self.id = id
        self.contentHash = contentHash
        self.originalURLString = originalURLString
        self.ocrText = ocrText
    }
}

nonisolated struct DuplicateMatch: Sendable, Equatable {
    enum Kind: String, Sendable {
        case contentHash
        case normalizedURL
        case similarOCR
    }

    var matchedID: UUID
    var kind: Kind
}

/// Flags possible duplicates. Never deletes.
nonisolated struct DuplicateDetectionService: Sendable {
    var ocrSimilarityThreshold: Double

    init(ocrSimilarityThreshold: Double = 0.92) {
        self.ocrSimilarityThreshold = ocrSimilarityThreshold
    }

    func findMatches(for candidate: DuplicateCandidate, in others: [DuplicateCandidate]) -> [DuplicateMatch] {
        var matches: [DuplicateMatch] = []
        for other in others where other.id != candidate.id {
            if let hash = candidate.contentHash,
               let otherHash = other.contentHash,
               !hash.isEmpty,
               hash == otherHash {
                matches.append(DuplicateMatch(matchedID: other.id, kind: .contentHash))
                continue
            }

            if let url = candidate.originalURLString.flatMap(URLNormalizer.normalize),
               let otherURL = other.originalURLString.flatMap(URLNormalizer.normalize),
               url == otherURL {
                matches.append(DuplicateMatch(matchedID: other.id, kind: .normalizedURL))
                continue
            }

            if let left = normalizeOCR(candidate.ocrText),
               let right = normalizeOCR(other.ocrText),
               !left.isEmpty,
               similarity(left, right) >= ocrSimilarityThreshold {
                matches.append(DuplicateMatch(matchedID: other.id, kind: .similarOCR))
            }
        }
        return matches
    }

    func isPossibleDuplicate(_ candidate: DuplicateCandidate, against others: [DuplicateCandidate]) -> Bool {
        !findMatches(for: candidate, in: others).isEmpty
    }

    private func normalizeOCR(_ text: String?) -> String? {
        guard let text else { return nil }
        let lowered = text.lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return lowered.isEmpty ? nil : lowered
    }

    /// Dice coefficient over character bigrams.
    private func similarity(_ a: String, _ b: String) -> Double {
        if a == b { return 1 }
        guard a.count > 1, b.count > 1 else {
            return a == b ? 1 : 0
        }
        let aGrams = bigrams(a)
        let bGrams = bigrams(b)
        guard !aGrams.isEmpty, !bGrams.isEmpty else { return 0 }
        var overlap = 0
        var bCopy = bGrams
        for gram in aGrams {
            if let idx = bCopy.firstIndex(of: gram) {
                overlap += 1
                bCopy.remove(at: idx)
            }
        }
        return (2.0 * Double(overlap)) / Double(aGrams.count + bGrams.count)
    }

    private func bigrams(_ string: String) -> [String] {
        let chars = Array(string)
        guard chars.count > 1 else { return [] }
        var result: [String] = []
        result.reserveCapacity(chars.count - 1)
        for i in 0..<(chars.count - 1) {
            result.append(String(chars[i...i + 1]))
        }
        return result
    }
}
