import Foundation
import SwiftData

@Model
final class ReminderRecord {
    var id: UUID
    var taskID: UUID
    var notificationIdentifier: String
    var scheduledDate: Date
    var reminderTypeRawValue: String

    var task: SiftTask?

    var reminderType: ReminderType {
        get { ReminderType(rawValue: reminderTypeRawValue) ?? .custom }
        set { reminderTypeRawValue = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        taskID: UUID,
        task: SiftTask? = nil,
        notificationIdentifier: String,
        scheduledDate: Date,
        reminderType: ReminderType
    ) {
        self.id = id
        self.taskID = taskID
        self.task = task
        self.notificationIdentifier = notificationIdentifier
        self.scheduledDate = scheduledDate
        self.reminderTypeRawValue = reminderType.rawValue
    }
}
