import Foundation

nonisolated struct ProcessingInput: Sendable {
    var ocrText: String
    var imageData: Data?
    var sourceType: SourceType
    var timezone: TimeZone
    var currentDate: Date
    var originalURLString: String?
    var detectedURLs: [String]
    var detectedEmails: [String]

    init(
        ocrText: String,
        imageData: Data? = nil,
        sourceType: SourceType,
        timezone: TimeZone = DateFormatters.losAngelesTimeZone(),
        currentDate: Date = .now,
        originalURLString: String? = nil,
        detectedURLs: [String] = [],
        detectedEmails: [String] = []
    ) {
        self.ocrText = ocrText
        self.imageData = imageData
        self.sourceType = sourceType
        self.timezone = timezone
        self.currentDate = currentDate
        self.originalURLString = originalURLString
        self.detectedURLs = detectedURLs
        self.detectedEmails = detectedEmails
    }
}

nonisolated struct AIExtractionResponse: Codable, Sendable, Equatable {
    var sourceSummary: String
    var containsActionableInformation: Bool
    var items: [AIExtractedItem]

    enum CodingKeys: String, CodingKey {
        case sourceSummary = "source_summary"
        case containsActionableInformation = "contains_actionable_information"
        case items
    }

    init(
        sourceSummary: String = "",
        containsActionableInformation: Bool = false,
        items: [AIExtractedItem] = []
    ) {
        self.sourceSummary = sourceSummary
        self.containsActionableInformation = containsActionableInformation
        self.items = items
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sourceSummary = FlexibleJSON.string(from: container, forKey: .sourceSummary) ?? ""
        containsActionableInformation = FlexibleJSON.bool(
            from: container,
            forKey: .containsActionableInformation,
            default: false
        ) ?? false
        if let lossy = try? container.decode(LossyDecodableArray<AIExtractedItem>.self, forKey: .items) {
            items = lossy.elements
        } else if let decoded = try? container.decode([AIExtractedItem].self, forKey: .items) {
            items = decoded
        } else {
            items = []
        }
    }
}

nonisolated struct AIExtractedItem: Codable, Sendable, Equatable {
    var title: String
    var category: String
    var summaryText: String?
    var proposedStatus: String?
    var dueDate: String?
    var dueDateText: String?
    var dueDateIsInferred: Bool?
    var eventStartDate: String?
    var eventEndDate: String?
    var dateIsInferred: Bool?
    var locationName: String?
    var address: String?
    var organizationName: String?
    var costText: String?
    var eligibilityText: String?
    var estimatedEffortText: String?
    var applicationURL: String?
    var officialURL: String?
    var originalSourceURL: String?
    var suggestedSearchQuery: String?
    var suggestedCollectionNames: [String]?
    var priority: String?
    var confidence: Double
    var dateConfidence: Double?
    var requiresDateConfirmation: Bool?
    var requiresLinkConfirmation: Bool?
    var reasoningSummary: String?
    var evidenceText: String?

    enum CodingKeys: String, CodingKey {
        case title
        case category
        case summaryText = "summary_text"
        case proposedStatus = "proposed_status"
        case dueDate = "due_date"
        case dueDateText = "due_date_text"
        case dueDateIsInferred = "due_date_is_inferred"
        case eventStartDate = "event_start_date"
        case eventEndDate = "event_end_date"
        case dateIsInferred = "date_is_inferred"
        case locationName = "location_name"
        case address
        case organizationName = "organization_name"
        case costText = "cost_text"
        case eligibilityText = "eligibility_text"
        case estimatedEffortText = "estimated_effort_text"
        case applicationURL = "application_url"
        case officialURL = "official_url"
        case originalSourceURL = "original_source_url"
        case suggestedSearchQuery = "suggested_search_query"
        case suggestedCollectionNames = "suggested_collection_names"
        case priority
        case confidence
        case dateConfidence = "date_confidence"
        case requiresDateConfirmation = "requires_date_confirmation"
        case requiresLinkConfirmation = "requires_link_confirmation"
        case reasoningSummary = "reasoning_summary"
        case evidenceText = "evidence_text"
    }

    private enum AlternateKeys: String, CodingKey {
        case dueDateConfidence = "due_date_confidence"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedTitle = FlexibleJSON.string(from: container, forKey: .title)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !decodedTitle.isEmpty else {
            throw DecodingError.dataCorruptedError(
                forKey: .title,
                in: container,
                debugDescription: "Missing title"
            )
        }

        title = decodedTitle
        category = FlexibleJSON.string(from: container, forKey: .category) ?? ItemCategory.task.rawValue
        summaryText = FlexibleJSON.string(from: container, forKey: .summaryText)
        proposedStatus = FlexibleJSON.string(from: container, forKey: .proposedStatus)
        dueDate = FlexibleJSON.string(from: container, forKey: .dueDate)
        dueDateText = FlexibleJSON.string(from: container, forKey: .dueDateText)
        dueDateIsInferred = FlexibleJSON.bool(from: container, forKey: .dueDateIsInferred)
        eventStartDate = FlexibleJSON.string(from: container, forKey: .eventStartDate)
        eventEndDate = FlexibleJSON.string(from: container, forKey: .eventEndDate)
        dateIsInferred = FlexibleJSON.bool(from: container, forKey: .dateIsInferred)
        locationName = FlexibleJSON.string(from: container, forKey: .locationName)
        address = FlexibleJSON.string(from: container, forKey: .address)
        organizationName = FlexibleJSON.string(from: container, forKey: .organizationName)
        costText = FlexibleJSON.string(from: container, forKey: .costText)
        eligibilityText = FlexibleJSON.string(from: container, forKey: .eligibilityText)
        estimatedEffortText = FlexibleJSON.string(from: container, forKey: .estimatedEffortText)
        applicationURL = FlexibleJSON.string(from: container, forKey: .applicationURL)
        officialURL = FlexibleJSON.string(from: container, forKey: .officialURL)
        originalSourceURL = FlexibleJSON.string(from: container, forKey: .originalSourceURL)
        suggestedSearchQuery = FlexibleJSON.string(from: container, forKey: .suggestedSearchQuery)
        suggestedCollectionNames = FlexibleJSON.stringArray(from: container, forKey: .suggestedCollectionNames)
        priority = FlexibleJSON.string(from: container, forKey: .priority)
        confidence = FlexibleJSON.double(from: container, forKey: .confidence, default: 0.5) ?? 0.5
        let primaryDateConfidence = FlexibleJSON.double(from: container, forKey: .dateConfidence)
        if let primaryDateConfidence {
            dateConfidence = primaryDateConfidence
        } else {
            let alt = try decoder.container(keyedBy: AlternateKeys.self)
            dateConfidence = FlexibleJSON.double(from: alt, forKey: .dueDateConfidence)
        }
        requiresDateConfirmation = FlexibleJSON.bool(from: container, forKey: .requiresDateConfirmation)
        requiresLinkConfirmation = FlexibleJSON.bool(from: container, forKey: .requiresLinkConfirmation)
        reasoningSummary = FlexibleJSON.string(from: container, forKey: .reasoningSummary)
        evidenceText = FlexibleJSON.string(from: container, forKey: .evidenceText)
    }

    init(
        title: String,
        category: String = ItemCategory.task.rawValue,
        summaryText: String? = nil,
        proposedStatus: String? = TaskStatus.todo.rawValue,
        dueDate: String? = nil,
        dueDateText: String? = nil,
        dueDateIsInferred: Bool? = nil,
        eventStartDate: String? = nil,
        eventEndDate: String? = nil,
        dateIsInferred: Bool? = nil,
        locationName: String? = nil,
        address: String? = nil,
        organizationName: String? = nil,
        costText: String? = nil,
        eligibilityText: String? = nil,
        estimatedEffortText: String? = nil,
        applicationURL: String? = nil,
        officialURL: String? = nil,
        originalSourceURL: String? = nil,
        suggestedSearchQuery: String? = nil,
        suggestedCollectionNames: [String]? = nil,
        priority: String? = Priority.medium.rawValue,
        confidence: Double = 0.5,
        dateConfidence: Double? = nil,
        requiresDateConfirmation: Bool? = nil,
        requiresLinkConfirmation: Bool? = nil,
        reasoningSummary: String? = nil,
        evidenceText: String? = nil
    ) {
        self.title = title
        self.category = category
        self.summaryText = summaryText
        self.proposedStatus = proposedStatus
        self.dueDate = dueDate
        self.dueDateText = dueDateText
        self.dueDateIsInferred = dueDateIsInferred
        self.eventStartDate = eventStartDate
        self.eventEndDate = eventEndDate
        self.dateIsInferred = dateIsInferred
        self.locationName = locationName
        self.address = address
        self.organizationName = organizationName
        self.costText = costText
        self.eligibilityText = eligibilityText
        self.estimatedEffortText = estimatedEffortText
        self.applicationURL = applicationURL
        self.officialURL = officialURL
        self.originalSourceURL = originalSourceURL
        self.suggestedSearchQuery = suggestedSearchQuery
        self.suggestedCollectionNames = suggestedCollectionNames
        self.priority = priority
        self.confidence = confidence
        self.dateConfidence = dateConfidence
        self.requiresDateConfirmation = requiresDateConfirmation
        self.requiresLinkConfirmation = requiresLinkConfirmation
        self.reasoningSummary = reasoningSummary
        self.evidenceText = evidenceText
    }

    var resolvedCategory: ItemCategory {
        ItemCategory(rawValue: category) ?? .task
    }

    var resolvedPriority: Priority {
        Priority(rawValue: priority ?? "") ?? .medium
    }

    var resolvedProposedStatus: TaskStatus {
        TaskStatus(rawValue: proposedStatus ?? "") ?? .todo
    }
}

extension AIExtractionResponse {
    static var empty: AIExtractionResponse {
        AIExtractionResponse(
            sourceSummary: "No actionable information detected.",
            containsActionableInformation: false,
            items: []
        )
    }
}
