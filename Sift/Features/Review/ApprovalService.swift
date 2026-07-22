import Foundation
import SwiftData
import UserNotifications

@MainActor
struct ApprovalService {
    let notificationService: NotificationService
    let settings: SettingsStore

    @discardableResult
    func approve(
        draft: DraftItem,
        dateConfirmed: Bool,
        linkConfirmed: Bool,
        selectedCollectionNames: [String] = [],
        remindDays: [Int]? = nil,
        modelContext: ModelContext
    ) async throws -> SiftTask {
        let trimmedTitle = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            throw ApprovalServiceError.emptyTitle
        }

        let task = SiftTask(
            sourceItemID: draft.sourceItemID,
            title: trimmedTitle,
            summaryText: draft.summaryText,
            category: draft.category,
            status: draft.proposedStatus == .inbox ? .todo : draft.proposedStatus,
            priority: draft.priority,
            dueDate: draft.dueDate,
            eventStartDate: draft.eventStartDate,
            eventEndDate: draft.eventEndDate,
            locationName: draft.locationName,
            address: draft.address,
            organizationName: draft.organizationName,
            costText: draft.costText,
            eligibilityText: draft.eligibilityText,
            estimatedEffortText: draft.estimatedEffortText,
            officialURLString: draft.officialURLString,
            officialURLProvenance: draft.officialURLProvenance,
            originalSourceURLString: draft.originalSourceURLString,
            originalSourceURLProvenance: draft.originalSourceURLProvenance,
            isDateConfirmed: dateConfirmed && draft.dueDate != nil,
            isLinkConfirmed: linkConfirmed && draft.officialURLString != nil,
            extractionConfidence: draft.confidence
        )

        modelContext.insert(task)

        let names = selectedCollectionNames
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for name in names {
            let collection = try findOrCreateCollection(named: name, modelContext: modelContext)
            let alreadyMember = task.memberships.contains { $0.collectionID == collection.id }
            guard !alreadyMember else { continue }
            let membership = CollectionMembership(task: task, collection: collection)
            modelContext.insert(membership)
            collection.updatedAt = .now
        }

        draft.isApproved = true
        draft.isDismissed = false
        draft.updatedAt = .now
        draft.requiresDateConfirmation = !task.isDateConfirmed && draft.dueDate != nil
        draft.requiresLinkConfirmation = !task.isLinkConfirmed && (draft.officialURLString != nil || draft.searchQuery != nil)

        if let source = draft.sourceItem {
            if !source.drafts.contains(where: \.isPendingReview) {
                source.processingStatus = .completed
                source.updatedAt = .now
            }
        }

        if task.isDateConfirmed, task.dueDate != nil {
            let days = remindDays ?? settings.defaultReminderDays
            var status = await notificationService.authorizationStatus()
            if status == .notDetermined {
                _ = await notificationService.requestAuthorization()
                status = await notificationService.authorizationStatus()
            }
            if status == .authorized || status == .provisional {
                try await notificationService.scheduleReminders(
                    for: task,
                    daysBefore: days,
                    modelContext: modelContext
                )
            }
        }

        try modelContext.save()
        return task
    }

    func dismiss(draft: DraftItem, modelContext: ModelContext) throws {
        draft.isDismissed = true
        draft.isApproved = false
        draft.updatedAt = .now

        if let source = draft.sourceItem {
            if !source.drafts.contains(where: \.isPendingReview) {
                let remainingApproved = source.drafts.contains(where: \.isApproved)
                source.processingStatus = remainingApproved ? .completed : .dismissed
                source.updatedAt = .now
            }
        }

        try modelContext.save()
    }

    func deleteSource(
        _ source: SourceItem,
        modelContext: ModelContext,
        mediaStore: MediaStore
    ) async throws {
        let mediaNames = [source.localMediaFilename, source.thumbnailFilename].compactMap { $0 }
        for draft in source.drafts {
            modelContext.delete(draft)
        }
        modelContext.delete(source)
        try modelContext.save()

        for name in mediaNames {
            try? await mediaStore.delete(name)
        }
    }

    private func findOrCreateCollection(named name: String, modelContext: ModelContext) throws -> SiftCollection {
        let descriptor = FetchDescriptor<SiftCollection>(
            predicate: #Predicate { $0.name == name }
        )
        if let existing = try modelContext.fetch(descriptor).first {
            return existing
        }
        let collection = SiftCollection(name: name)
        modelContext.insert(collection)
        return collection
    }
}

enum ApprovalServiceError: LocalizedError {
    case emptyTitle

    var errorDescription: String? {
        switch self {
        case .emptyTitle: return "Add a title before saving."
        }
    }
}
