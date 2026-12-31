import Foundation
import UserNotifications
import SwiftData

/// The parts of `UNUserNotificationCenter` Sift uses, so reminder logic can be tested without a permission prompt.
@MainActor
protocol ReminderNotificationCenter {
    func currentAuthorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func add(_ request: UNNotificationRequest) async throws
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
    func removeAllPendingNotificationRequests()
}

extension UNUserNotificationCenter: ReminderNotificationCenter {
    func currentAuthorizationStatus() async -> UNAuthorizationStatus {
        await notificationSettings().authorizationStatus
    }
}

@MainActor
final class NotificationService {
    private let center: any ReminderNotificationCenter
    private let log = SiftLogger.notifications
    private var lastSync: Task<Void, Never>?

    init(center: any ReminderNotificationCenter = UNUserNotificationCenter.current()) {
        self.center = center
    }

    /// Refreshes and returns the current notification authorization status.
    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.currentAuthorizationStatus()
    }

    /// Request permission when needed (e.g. after first confirmed deadline). Not on launch.
    @discardableResult
    func requestAuthorization() async -> Bool {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            log.info(granted ? "Notification permission granted" : "Notification permission denied")
            return granted
        } catch {
            log.error("Notification permission request failed", error: error)
            return false
        }
    }

    /// Schedules default 7-day and 1-day reminders with stable IDs. Only when date is confirmed.
    func scheduleDefaultReminders(for task: SiftTask, modelContext: ModelContext) async throws {
        try await scheduleReminders(for: task, daysBefore: [7, 1], modelContext: modelContext)
    }

    /// Call after any change to a task's status, date or title: replaces its reminders, or removes them
    /// when it no longer needs any. Runs one sync at a time so rapid edits end on the latest values.
    @discardableResult
    func syncReminders(
        for task: SiftTask,
        daysBefore: [Int],
        modelContext: ModelContext
    ) -> Task<Void, Never> {
        let previous = lastSync
        let sync = Task {
            await previous?.value
            do {
                try await scheduleReminders(for: task, daysBefore: daysBefore, modelContext: modelContext)
                try modelContext.save()
            } catch {
                log.error("Reminder sync failed", error: error)
            }
        }
        lastSync = sync
        return sync
    }

    /// Replaces the task's reminders. Finished tasks and unconfirmed or missing dates end up with none.
    func scheduleReminders(
        for task: SiftTask,
        daysBefore: [Int],
        modelContext: ModelContext
    ) async throws {
        await cancelReminders(for: task, modelContext: modelContext)
        guard task.isActive, task.isDateConfirmed, task.dueDate != nil, !daysBefore.isEmpty else { return }

        var status = await authorizationStatus()
        if status == .notDetermined {
            _ = await requestAuthorization()
            status = await authorizationStatus()
        }
        guard status == .authorized || status == .provisional, let dueDate = task.dueDate else { return }

        for days in daysBefore where days > 0 {
            guard let fireDate = Calendar.current.date(byAdding: .day, value: -days, to: dueDate),
                  fireDate > .now else { continue }

            let identifier = Self.stableIdentifier(taskID: task.id, daysBefore: days)
            let content = UNMutableNotificationContent()
            content.title = "Upcoming: \(task.title)"
            content.body = days == 1 ? "Due tomorrow." : "Due in \(days) days."
            content.sound = .default

            let components = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute],
                from: fireDate
            )
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
            try await center.add(request)

            let reminderType: ReminderType
            switch days {
            case 7: reminderType = .sevenDaysBefore
            case 1: reminderType = .oneDayBefore
            default: reminderType = .custom
            }

            let record = ReminderRecord(
                taskID: task.id,
                task: task,
                notificationIdentifier: identifier,
                scheduledDate: fireDate,
                reminderType: reminderType
            )
            modelContext.insert(record)
        }
    }

    func cancelReminders(for task: SiftTask, modelContext: ModelContext) async {
        let ids = task.reminders.map(\.notificationIdentifier)
        center.removePendingNotificationRequests(withIdentifiers: ids)
        for reminder in task.reminders {
            modelContext.delete(reminder)
        }
    }

    func cancel(identifier: String) {
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
    }

    func removeAllPending() async {
        center.removeAllPendingNotificationRequests()
        log.info("Removed all pending notifications")
    }

    static func stableIdentifier(taskID: UUID, daysBefore: Int) -> String {
        "sift.task.\(taskID.uuidString).\(daysBefore)d"
    }
}
