import Foundation
import SwiftData

@Model
final class CollectionMembership {
    var id: UUID
    var taskID: UUID
    var collectionID: UUID
    var createdAt: Date

    var task: SiftTask?
    var collection: SiftCollection?

    init(
        id: UUID = UUID(),
        task: SiftTask,
        collection: SiftCollection,
        createdAt: Date = .now
    ) {
        self.id = id
        self.taskID = task.id
        self.collectionID = collection.id
        self.createdAt = createdAt
        self.task = task
        self.collection = collection
    }

    init(
        id: UUID = UUID(),
        taskID: UUID,
        collectionID: UUID,
        createdAt: Date = .now
    ) {
        self.id = id
        self.taskID = taskID
        self.collectionID = collectionID
        self.createdAt = createdAt
    }
}
