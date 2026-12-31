import Foundation
import SwiftData

/// Permanently deletes a task with its reminders, and the import behind it once nothing else needs that import.
@MainActor
struct TaskDeletionService {
    let notificationService: NotificationService
    let mediaStore: MediaStore

    func delete(_ task: SiftTask, modelContext: ModelContext) async throws {
        await notificationService.waitForPendingSync()
        // Already deleted, e.g. by a second tap.
        guard task.modelContext != nil, !task.isDeleted else { return }

        let source = try unusedSource(after: task, modelContext: modelContext)
        let mediaNames = [source?.localMediaFilename, source?.thumbnailFilename].compactMap { $0 }

        await notificationService.cancelReminders(for: task, modelContext: modelContext)
        modelContext.delete(task)
        if let source { modelContext.delete(source) }
        try modelContext.save()

        for name in mediaNames {
            try? await mediaStore.delete(name)
        }
    }

    /// The task's import, unless another task came from it or one of its drafts is still in the Inbox.
    private func unusedSource(after task: SiftTask, modelContext: ModelContext) throws -> SourceItem? {
        guard let sourceID = task.sourceItemID else { return nil }
        let taskID = task.id
        let otherTasks = try modelContext.fetchCount(FetchDescriptor<SiftTask>(
            predicate: #Predicate { $0.sourceItemID == sourceID && $0.id != taskID }
        ))
        guard otherTasks == 0 else { return nil }
        let source = try modelContext.fetch(FetchDescriptor<SourceItem>(
            predicate: #Predicate { $0.id == sourceID }
        )).first
        guard let source, source.drafts.allSatisfy(\.isApproved) else { return nil }
        return source
    }
}
