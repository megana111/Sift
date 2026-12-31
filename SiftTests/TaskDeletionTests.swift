import Testing
import Foundation
import SwiftData
@testable import Sift

@MainActor
struct TaskDeletionTests {
    private let center = FakeCenter()
    private let notifications: NotificationService
    private let service: TaskDeletionService
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init() throws {
        notifications = NotificationService(center: center)
        service = TaskDeletionService(notificationService: notifications, mediaStore: MediaStore())
        container = try ModelContainer(
            for: SourceItem.self, DraftItem.self, SiftTask.self, SiftCollection.self,
            CollectionMembership.self, ReminderRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
    }

    private func count<T: PersistentModel>(_ type: T.Type) throws -> Int {
        try context.fetchCount(FetchDescriptor<T>())
    }

    private func makeTask(source: SourceItem? = nil) -> SiftTask {
        let task = SiftTask(
            sourceItemID: source?.id, title: "Return books", dueDate: Date().adding(days: 20), isDateConfirmed: true
        )
        context.insert(task)
        return task
    }

    private func makeSource() -> SourceItem {
        let source = SourceItem(sourceType: .sharedText)
        context.insert(source)
        return source
    }

    private func addDraft(to source: SourceItem, approved: Bool) {
        let draft = DraftItem(sourceItemID: source.id, sourceItem: source, title: "Draft")
        draft.isApproved = approved
        context.insert(draft)
    }

    @Test func removesTaskRemindersAndMembershipButKeepsCollection() async throws {
        let task = makeTask()
        let collection = SiftCollection(name: "Library")
        context.insert(collection)
        context.insert(CollectionMembership(task: task, collection: collection))
        // Not awaited: deletion must wait for a reminder update already under way.
        notifications.syncReminders(for: task, daysBefore: [7, 1], modelContext: context)

        try await service.delete(task, modelContext: context)

        #expect(center.pending.isEmpty)
        #expect(try count(SiftTask.self) == 0)
        #expect(try count(ReminderRecord.self) == 0)
        #expect(try count(CollectionMembership.self) == 0)
        #expect(try count(SiftCollection.self) == 1)
    }

    @Test func laterReminderUpdateDoesNotReviveTask() async throws {
        let task = makeTask()
        try await service.delete(task, modelContext: context)
        await notifications.syncReminders(for: task, daysBefore: [7, 1], modelContext: context).value
        #expect(center.pending.isEmpty)
        #expect(try count(ReminderRecord.self) == 0)
    }

    @Test func deletesImportNothingElseUses() async throws {
        let source = makeSource()
        addDraft(to: source, approved: true)
        try await service.delete(makeTask(source: source), modelContext: context)
        #expect(try count(SourceItem.self) == 0)
        #expect(try count(DraftItem.self) == 0)
    }

    @Test func keepsImportUsedByAnotherTask() async throws {
        let source = makeSource()
        let other = makeTask(source: source)
        try await service.delete(makeTask(source: source), modelContext: context)
        #expect(try count(SourceItem.self) == 1)
        #expect(try context.fetch(FetchDescriptor<SiftTask>()).map(\.id) == [other.id])
    }

    @Test func keepsImportWithDraftsStillInInbox() async throws {
        let source = makeSource()
        addDraft(to: source, approved: true)
        addDraft(to: source, approved: false)
        try await service.delete(makeTask(source: source), modelContext: context)
        #expect(try count(SourceItem.self) == 1)
        #expect(try count(DraftItem.self) == 2)
    }
}
