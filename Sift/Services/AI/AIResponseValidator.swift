import Foundation

nonisolated enum AIResponseValidator {
    /// Validates and normalizes a response. Drops clearly invalid items.
    static func validate(_ response: AIExtractionResponse) -> AIExtractionResponse {
        var copy = response
        copy.items = response.items.compactMap { validateItem($0) }
        if copy.items.isEmpty {
            copy.containsActionableInformation = false
            if copy.sourceSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                copy.sourceSummary = "No actionable information detected."
            }
        } else {
            copy.containsActionableInformation = true
        }
        return copy
    }

    static func validateItem(_ item: AIExtractedItem) -> AIExtractedItem? {
        var result = item
        let trimmedTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return nil }
        guard trimmedTitle.count <= 200 else { return nil }

        let lowered = trimmedTitle.lowercased()
        // Short placeholders must match exactly: real titles can contain them ("Sign in/apply today").
        let placeholders = ["n/a", "null", "undefined"]
        let nonsense = ["lorem ipsum", "example item", "test item 123"]
        if placeholders.contains(lowered) || nonsense.contains(where: lowered.contains) {
            return nil
        }

        if ItemCategory(rawValue: item.category) == nil {
            result.category = ItemCategory.task.rawValue
        }

        if let priority = item.priority, Priority(rawValue: priority) == nil {
            result.priority = Priority.medium.rawValue
        }

        if let status = item.proposedStatus, TaskStatus(rawValue: status) == nil {
            result.proposedStatus = TaskStatus.todo.rawValue
        }

        result.confidence = clamp01(item.confidence)
        if let dateConfidence = item.dateConfidence {
            result.dateConfidence = clamp01(dateConfidence)
        }

        result.title = trimmedTitle
        result.summaryText = trimmedOptional(item.summaryText)
        result.dueDateText = trimmedOptional(item.dueDateText)
        result.locationName = trimmedOptional(item.locationName)
        result.address = trimmedOptional(item.address)
        result.organizationName = trimmedOptional(item.organizationName)
        result.costText = trimmedOptional(item.costText)
        result.eligibilityText = trimmedOptional(item.eligibilityText)
        result.estimatedEffortText = trimmedOptional(item.estimatedEffortText)
        result.suggestedSearchQuery = trimmedOptional(item.suggestedSearchQuery)
        result.reasoningSummary = trimmedOptional(item.reasoningSummary)
        result.evidenceText = trimmedOptional(item.evidenceText)

        result.applicationURL = normalizeURL(item.applicationURL)
        result.officialURL = normalizeURL(item.officialURL)
        result.originalSourceURL = normalizeURL(item.originalSourceURL)

        if let official = result.officialURL,
           looksInventedURL(official),
           (result.suggestedSearchQuery == nil || result.suggestedSearchQuery?.isEmpty == true) {
            result.suggestedSearchQuery = trimmedTitle
            result.officialURL = nil
            result.requiresLinkConfirmation = true
        }

        if result.dueDate != nil || result.eventStartDate != nil {
            let inferred = result.dueDateIsInferred == true || result.dateIsInferred == true
            if inferred {
                result.requiresDateConfirmation = true
            }
        }

        if let names = result.suggestedCollectionNames {
            result.suggestedCollectionNames = names
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }

        return result
    }

    static func clamp01(_ value: Double) -> Double {
        min(1, max(0, value))
    }

    private static func trimmedOptional(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func normalizeURL(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return URLNormalizer.normalize(value) ?? value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func looksInventedURL(_ urlString: String) -> Bool {
        let lowered = urlString.lowercased()
        let suspicious = ["example.com", "placeholder", "yourdomain", "official-site.com", "apply-here.com"]
        return suspicious.contains { lowered.contains($0) }
    }
}
