import Foundation

/// For previews and tests only — never used in production app flow.
nonisolated struct MockAIProcessingService: AIProcessingService {
    func analyze(input: ProcessingInput) async throws -> AIExtractionResponse {
        let text = input.ocrText.lowercased()

        if text.contains("meme") || text.contains("lol") && !text.contains("apply") {
            return .empty
        }

        if text.contains("cafe luna") || text.contains("veggie galaxy") || text.contains("restaurants") {
            let names = ["Cafe Luna", "Veggie Galaxy", "Sarma", "Myers + Chang", "Clover"]
            let items = names.map {
                AIExtractedItem(
                    title: $0,
                    category: ItemCategory.place.rawValue,
                    summaryText: "Restaurant recommendation in Boston",
                    locationName: $0,
                    suggestedCollectionNames: ["Boston places", "Restaurants"],
                    confidence: 0.9,
                    evidenceText: $0
                )
            }
            return AIExtractionResponse(
                sourceSummary: "Restaurant list in Boston",
                containsActionableInformation: true,
                items: items
            )
        }

        if text.contains("friday") {
            let relative = RelativeDateParser.parse(in: input.ocrText, referenceDate: input.currentDate, timeZone: input.timezone)
            return AIExtractionResponse(
                sourceSummary: "Scholarship with relative deadline",
                containsActionableInformation: true,
                items: [
                    AIExtractedItem(
                        title: "Scholarship applications",
                        category: ItemCategory.application.rawValue,
                        dueDate: relative.map { DateFormatters.iso8601String(from: $0.date) },
                        dueDateText: relative?.originalPhrase ?? "Friday",
                        dueDateIsInferred: true,
                        suggestedSearchQuery: "scholarship applications official",
                        confidence: 0.8,
                        dateConfidence: relative?.confidence,
                        requiresDateConfirmation: true,
                        evidenceText: "Scholarship applications close Friday!"
                    )
                ]
            )
        }

        if text.contains("future builders") || text.contains("fellowship") {
            return AIExtractionResponse(
                sourceSummary: "Fellowship application",
                containsActionableInformation: true,
                items: [
                    AIExtractedItem(
                        title: "Apply to Future Builders Fellowship",
                        category: ItemCategory.application.rawValue,
                        summaryText: "A fellowship for first-year college students interested in entrepreneurship.",
                        dueDate: "2026-09-14T23:59:00-04:00",
                        dueDateText: "Applications close September 14",
                        dueDateIsInferred: false,
                        eligibilityText: "Open to first-year college students",
                        suggestedSearchQuery: "Future Builders Fellowship first-year students official application",
                        suggestedCollectionNames: ["Applications", "Summer programs"],
                        confidence: 0.94,
                        dateConfidence: 0.95,
                        requiresDateConfirmation: false,
                        evidenceText: "Applications close September 14. Open to first-year students."
                    )
                ]
            )
        }

        if text.contains("interview") {
            return AIExtractionResponse(
                sourceSummary: "Interview prep content",
                containsActionableInformation: true,
                items: [
                    AIExtractedItem(
                        title: "Review product management interview tips",
                        category: ItemCategory.content.rawValue,
                        summaryText: "Reference material for PM interview prep.",
                        confidence: 0.7,
                        evidenceText: String(input.ocrText.prefix(200))
                    )
                ]
            )
        }

        return AIExtractionResponse(
            sourceSummary: "Generic saved item",
            containsActionableInformation: true,
            items: [
                AIExtractedItem(
                    title: String(input.ocrText.split(separator: "\n").first.map(String.init)?.prefix(80) ?? "Saved item"),
                    category: ItemCategory.task.rawValue,
                    confidence: 0.5,
                    evidenceText: String(input.ocrText.prefix(300))
                )
            ]
        )
    }
}
