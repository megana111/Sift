import Foundation
import SwiftData

@Model
final class SiftTask {
    var id: UUID
    var sourceItemID: UUID?
    var title: String
    var summaryText: String?
    var categoryRawValue: String
    var statusRawValue: String
    var priorityRawValue: String
    var dueDate: Date?
    var eventStartDate: Date?
    var eventEndDate: Date?
    var locationName: String?
    var address: String?
    var organizationName: String?
    var costText: String?
    var eligibilityText: String?
    var estimatedEffortText: String?
    var officialURLString: String?
    var officialURLProvenanceRawValue: String?
    var originalSourceURLString: String?
    var originalSourceURLProvenanceRawValue: String?
    var userNotes: String?
    var createdAt: Date
    var updatedAt: Date
    var completedAt: Date?
    var isDateConfirmed: Bool
    var isLinkConfirmed: Bool
    var extractionConfidence: Double?
    var lastVerifiedAt: Date?

    @Relationship(deleteRule: .cascade, inverse: \CollectionMembership.task)
    var memberships: [CollectionMembership] = []

    @Relationship(deleteRule: .cascade, inverse: \ReminderRecord.task)
    var reminders: [ReminderRecord] = []

    var category: ItemCategory {
        get { ItemCategory(rawValue: categoryRawValue) ?? .task }
        set { categoryRawValue = newValue.rawValue }
    }

    var status: TaskStatus {
        get { TaskStatus(rawValue: statusRawValue) ?? .inbox }
        set { statusRawValue = newValue.rawValue }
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

    var collections: [SiftCollection] {
        memberships.compactMap(\.collection)
    }

    var isActive: Bool {
        switch status {
        case .completed, .archived, .expired:
            return false
        default:
            return true
        }
    }

    /// Changes status and keeps `completedAt` consistent with it.
    func updateStatus(_ newStatus: TaskStatus) {
        guard newStatus != status else { return }
        status = newStatus
        completedAt = newStatus == .completed ? .now : nil
        updatedAt = .now
    }

    init(
        id: UUID = UUID(),
        sourceItemID: UUID? = nil,
        title: String,
        summaryText: String? = nil,
        category: ItemCategory = .task,
        status: TaskStatus = .todo,
        priority: Priority = .medium,
        dueDate: Date? = nil,
        eventStartDate: Date? = nil,
        eventEndDate: Date? = nil,
        locationName: String? = nil,
        address: String? = nil,
        organizationName: String? = nil,
        costText: String? = nil,
        eligibilityText: String? = nil,
        estimatedEffortText: String? = nil,
        officialURLString: String? = nil,
        officialURLProvenance: LinkProvenance? = nil,
        originalSourceURLString: String? = nil,
        originalSourceURLProvenance: LinkProvenance? = nil,
        userNotes: String? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        completedAt: Date? = nil,
        isDateConfirmed: Bool = false,
        isLinkConfirmed: Bool = false,
        extractionConfidence: Double? = nil,
        lastVerifiedAt: Date? = nil
    ) {
        self.id = id
        self.sourceItemID = sourceItemID
        self.title = title
        self.summaryText = summaryText
        self.categoryRawValue = category.rawValue
        self.statusRawValue = status.rawValue
        self.priorityRawValue = priority.rawValue
        self.dueDate = dueDate
        self.eventStartDate = eventStartDate
        self.eventEndDate = eventEndDate
        self.locationName = locationName
        self.address = address
        self.organizationName = organizationName
        self.costText = costText
        self.eligibilityText = eligibilityText
        self.estimatedEffortText = estimatedEffortText
        self.officialURLString = officialURLString
        self.officialURLProvenanceRawValue = officialURLProvenance?.rawValue
        self.originalSourceURLString = originalSourceURLString
        self.originalSourceURLProvenanceRawValue = originalSourceURLProvenance?.rawValue
        self.userNotes = userNotes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.completedAt = completedAt
        self.isDateConfirmed = isDateConfirmed
        self.isLinkConfirmed = isLinkConfirmed
        self.extractionConfidence = extractionConfidence
        self.lastVerifiedAt = lastVerifiedAt
    }
}
