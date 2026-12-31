import Foundation

/// Builds a minimal draft-like extraction from OCR heuristics when no API key is configured.
nonisolated struct OCROnlyProcessingService: AIProcessingService {
    /// Stored on each draft, and how `DraftItem.isFromOCROnly` recognizes them.
    static let reasoningSummary = "OCR-only heuristic extraction; user review required."

    func analyze(input: ProcessingInput) async throws -> AIExtractionResponse {
        let allLines = input.ocrText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        // Screenshots start with the status bar ("9:41", "5G", "87%"), which is never the title.
        let contentLines = input.sourceType.isImage ? Array(allLines.drop(while: Self.isStatusBar)) : allLines
        let lines = contentLines.isEmpty ? allLines : contentLines

        let url = input.originalURLString ?? input.detectedURLs.first

        // A shared link or QR code may arrive without any text; the link itself is still worth reviewing.
        guard let firstLine = lines.first ?? url.map(Self.linkTitle) else {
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
            // Full timestamp, so "tonight" keeps its evening time.
            dueDate = DateFormatters.iso8601String(from: relative.date)
            dueDateText = relative.matchedText
            dueDateIsInferred = relative.isInferred
            requiresDateConfirmation = true
            dateConfidence = relative.isInferred ? 0.55 : 0.8
        }

        let fallbackSummary = lines.isEmpty
            ? "Saved from a link with no text."
            : "Created from on-device OCR (no AI key)."
        let item = AIExtractedItem(
            title: title,
            category: ItemCategory.task.rawValue,
            summaryText: summary.isEmpty ? fallbackSummary : summary,
            proposedStatus: TaskStatus.todo.rawValue,
            dueDate: dueDate,
            dueDateText: dueDateText,
            dueDateIsInferred: dueDateIsInferred,
            dateIsInferred: dueDateIsInferred,
            applicationURL: url,
            originalSourceURL: url,
            suggestedSearchQuery: nil,
            suggestedCollectionNames: [],
            priority: Priority.medium.rawValue,
            confidence: 0.4,
            dateConfidence: dateConfidence,
            requiresDateConfirmation: requiresDateConfirmation && dueDate != nil,
            requiresLinkConfirmation: url != nil,
            reasoningSummary: Self.reasoningSummary,
            evidenceText: lines.isEmpty ? url : String(input.ocrText.prefix(240))
        )

        return AIResponseValidator.validate(
            AIExtractionResponse(
                sourceSummary: "OCR-only draft from first line of text.",
                containsActionableInformation: true,
                items: [item]
            )
        )
    }

    /// True when every word is a time, number, symbol or network name.
    private static func isStatusBar(_ line: String) -> Bool {
        let networkWords: Set = ["am", "pm", "3g", "4g", "5g", "5g+", "5ge", "5guc", "5guw", "lte", "sos", "wifi", "wi-fi"]
        return line.lowercased().split(separator: " ").allSatisfy { word in
            networkWords.contains(String(word)) || !word.contains { $0.isLetter || "$€£/".contains($0) }
        }
    }

    /// Readable title for a bare link, e.g. `https://www.example.org/soup?x=1` → `example.org/soup`.
    private static func linkTitle(for urlString: String) -> String {
        guard let components = URLComponents(string: urlString),
              let host = components.host, !host.isEmpty else {
            return urlString
        }
        let site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        return components.path == "/" ? site : site + components.path
    }
}
