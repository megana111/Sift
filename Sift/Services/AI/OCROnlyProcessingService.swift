import Foundation

/// Builds a minimal draft-like extraction from OCR heuristics when no API key is configured.
nonisolated struct OCROnlyProcessingService: AIProcessingService {
    func analyze(input: ProcessingInput) async throws -> AIExtractionResponse {
        let lines = input.ocrText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard let firstLine = lines.first else {
            return .empty
        }

        let title = String(firstLine.prefix(120))
        let summary = lines.dropFirst().prefix(3).joined(separator: " ")
        let relative = RelativeDateParser.parse(in: input.ocrText, reference: input.currentDate, timeZone: input.timezone)

        var dueDate: String?
        var dueDateText: String?
        var dueDateIsInferred: Bool?
        var requiresDateConfirmation = true
        var dateConfidence: Double?

        if let relative {
            dueDate = DateFormatters.isoDateOnly.string(from: relative.date)
            dueDateText = relative.matchedText
            dueDateIsInferred = relative.isInferred
            requiresDateConfirmation = true
            dateConfidence = 0.55
        }

        let url = input.originalURLString ?? input.detectedURLs.first
        let item = AIExtractedItem(
            title: title,
            category: ItemCategory.task.rawValue,
            summaryText: summary.isEmpty ? "Created from on-device OCR (no AI key)." : summary,
            proposedStatus: TaskStatus.todo.rawValue,
            dueDate: dueDate,
            dueDateText: dueDateText,
            dueDateIsInferred: dueDateIsInferred,
            dateIsInferred: dueDateIsInferred,
            applicationURL: url,
            originalSourceURL: url,
            suggestedSearchQuery: nil,
            suggestedCollectionNames: ["Inbox"],
            priority: Priority.medium.rawValue,
            confidence: 0.4,
            dateConfidence: dateConfidence,
            requiresDateConfirmation: requiresDateConfirmation && dueDate != nil,
            requiresLinkConfirmation: url != nil,
            reasoningSummary: "OCR-only heuristic extraction; user review required.",
            evidenceText: String(input.ocrText.prefix(240))
        )

        return AIResponseValidator.validate(
            AIExtractionResponse(
                sourceSummary: "OCR-only draft from first line of text.",
                containsActionableInformation: true,
                items: [item]
            )
        )
    }
}
