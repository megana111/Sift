import Foundation
import SwiftData

@Model
final class DraftItem {
    var id: UUID
    var sourceItemID: UUID
    var title: String
    var summaryText: String?
    var categoryRawValue: String
    var proposedStatusRawValue: String
    var dueDate: Date?
    var dueDateText: String?
    var eventStartDate: Date?
    var eventEndDate: Date?
    var locationName: String?
    var address: String?
    var organizationName: String?
    var costText: String?
    var eligibilityText: String?
    var estimatedEffortText: String?
    var applicationURLString: String?
    var officialURLString: String?
    var officialURLProvenanceRawValue: String?
    var originalSourceURLString: String?
    var originalSourceURLProvenanceRawValue: String?
    var searchQuery: String?
    var priorityRawValue: String
    var confidence: Double
    var dateConfidence: Double?
    var requiresDateConfirmation: Bool
    var requiresLinkConfirmation: Bool
    var reasoningSummary: String?
    var evidenceText: String?
    var suggestedCollectionNamesJSON: String
    var createdAt: Date
    var updatedAt: Date
    var isApproved: Bool
    var isDismissed: Bool

    var sourceItem: SourceItem?

    var category: ItemCategory {
        get { ItemCategory(rawValue: categoryRawValue) ?? .task }
        set { categoryRawValue = newValue.rawValue }
    }

    var proposedStatus: TaskStatus {
        get { TaskStatus(rawValue: proposedStatusRawValue) ?? .inbox }
        set { proposedStatusRawValue = newValue.rawValue }
    }

    var priority: Priority {
        get { Priority(rawValue: priorityRawValue) ?? .medium }
        set { priorityRawValue = newValue.rawValue }
    }

    var officialURLProvenance: LinkProvenance? {
        get {
            guard let officialURLProvenanceRawValue else { return nil }
            return LinkProvenance(rawValue: officialURLProvenanceRawValue)
        }
        set { officialURLProvenanceRawValue = newValue?.rawValue }
    }

    var originalSourceURLProvenance: LinkProvenance? {
        get {
            guard let originalSourceURLProvenanceRawValue else { return nil }
            return LinkProvenance(rawValue: originalSourceURLProvenanceRawValue)
        }
        set { originalSourceURLProvenanceRawValue = newValue?.rawValue }
    }

    var suggestedCollectionNames: [String] {
        get {
            guard
                let data = suggestedCollectionNamesJSON.data(using: .utf8),
                let names = try? JSONDecoder().decode([String].self, from: data)
            else {
                return []
            }
            return names
        }
        set {
            if let data = try? JSONEncoder().encode(newValue),
               let json = String(data: data, encoding: .utf8) {
                suggestedCollectionNamesJSON = json
            } else {
                suggestedCollectionNamesJSON = "[]"
            }
        }
    }

    var applicationURL: URL? {
        get {
            guard let applicationURLString, !applicationURLString.isEmpty else { return nil }
            return URL(string: applicationURLString)
        }
        set { applicationURLString = newValue?.absoluteString }
    }

    var officialURL: URL? {
        get {
            guard let officialURLString, !officialURLString.isEmpty else { return nil }
            return URL(string: officialURLString)
        }
        set { officialURLString = newValue?.absoluteString }
    }

    var originalSourceURL: URL? {
        get {
            guard let originalSourceURLString, !originalSourceURLString.isEmpty else { return nil }
            return URL(string: originalSourceURLString)
        }
        set { originalSourceURLString = newValue?.absoluteString }
    }

    var isPendingReview: Bool {
        !isApproved && !isDismissed
    }

    /// OCR-only drafts carry fixed confidence values, so showing them would say nothing about the draft.
    var isFromOCROnly: Bool {
        reasoningSummary == OCROnlyProcessingService.reasoningSummary
    }

    /// Only an official link can be confirmed; the original source link needs no check.
    var hasLinkToConfirm: Bool {
        requiresLinkConfirmation && officialURLString?.isEmpty == false
    }

    /// The draft "Save & next" opens: the rest of this import first (oldest first, matching "Item 1 of 3"),
    /// then the other drafts awaiting review in Inbox order (newest first).
    func nextToReview(in drafts: [DraftItem]) -> DraftItem? {
        let others = drafts.filter { $0.id != id && $0.isPendingReview }
        return others.filter { $0.sourceItemID == sourceItemID }.min { $0.createdAt < $1.createdAt }
            ?? others.max { $0.createdAt < $1.createdAt }
    }

    init(
        id: UUID = UUID(),
        sourceItemID: UUID,
        sourceItem: SourceItem? = nil,
        title: String = "",
        summaryText: String? = nil,
        category: ItemCategory = .task,
        proposedStatus: TaskStatus = .todo,
        dueDate: Date? = nil,
        dueDateText: String? = nil,
        eventStartDate: Date? = nil,
        eventEndDate: Date? = nil,
        locationName: String? = nil,
        address: String? = nil,
        organizationName: String? = nil,
        costText: String? = nil,
        eligibilityText: String? = nil,
        estimatedEffortText: String? = nil,
        applicationURLString: String? = nil,
        officialURLString: String? = nil,
        officialURLProvenance: LinkProvenance? = nil,
        originalSourceURLString: String? = nil,
        originalSourceURLProvenance: LinkProvenance? = nil,
        searchQuery: String? = nil,
        priority: Priority = .medium,
        confidence: Double = 0,
        dateConfidence: Double? = nil,
        requiresDateConfirmation: Bool = false,
        requiresLinkConfirmation: Bool = false,
        reasoningSummary: String? = nil,
        evidenceText: String? = nil,
        suggestedCollectionNames: [String] = [],
        createdAt: Date = .now,
        updatedAt: Date = .now,
        isApproved: Bool = false,
        isDismissed: Bool = false
    ) {
        self.id = id
        self.sourceItemID = sourceItemID
        self.sourceItem = sourceItem
        self.title = title
        self.summaryText = summaryText
        self.categoryRawValue = category.rawValue
        self.proposedStatusRawValue = proposedStatus.rawValue
        self.dueDate = dueDate
        self.dueDateText = dueDateText
        self.eventStartDate = eventStartDate
        self.eventEndDate = eventEndDate
        self.locationName = locationName
        self.address = address
        self.organizationName = organizationName
        self.costText = costText
        self.eligibilityText = eligibilityText
        self.estimatedEffortText = estimatedEffortText
        self.applicationURLString = applicationURLString
        self.officialURLString = officialURLString
        self.officialURLProvenanceRawValue = officialURLProvenance?.rawValue
        self.originalSourceURLString = originalSourceURLString
        self.originalSourceURLProvenanceRawValue = originalSourceURLProvenance?.rawValue
        self.searchQuery = searchQuery
        self.priorityRawValue = priority.rawValue
        self.confidence = confidence
        self.dateConfidence = dateConfidence
        self.requiresDateConfirmation = requiresDateConfirmation
        self.requiresLinkConfirmation = requiresLinkConfirmation
        self.reasoningSummary = reasoningSummary
        self.evidenceText = evidenceText
        if let data = try? JSONEncoder().encode(suggestedCollectionNames),
           let json = String(data: data, encoding: .utf8) {
            self.suggestedCollectionNamesJSON = json
        } else {
            self.suggestedCollectionNamesJSON = "[]"
        }
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isApproved = isApproved
        self.isDismissed = isDismissed
    }
}
