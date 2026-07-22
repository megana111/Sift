import Foundation
import SwiftData

@Model
final class SiftCollection {
    var id: UUID
    var name: String
    var iconName: String?
    var createdAt: Date
    var updatedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \CollectionMembership.collection)
    var memberships: [CollectionMembership] = []

    var tasks: [SiftTask] {
        memberships.compactMap(\.task)
    }

    var taskCount: Int {
        memberships.count
    }

    init(
        id: UUID = UUID(),
        name: String,
        iconName: String? = "folder.fill",
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
