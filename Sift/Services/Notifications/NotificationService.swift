import Foundation
import UserNotifications
import SwiftData

@MainActor
final class NotificationService {
    private let center = UNUserNotificationCenter.current()
    private let log = SiftLogger.notifications

    /// Refreshes and returns the current notification authorization status.
    func authorizationStatus() async -> UNAuthorizationStatus {
        let status = await center.notificationSettings().authorizationStatus
        return status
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

    func scheduleReminders(
        for task: SiftTask,
        daysBefore: [Int],
        modelContext: ModelContext
    ) async throws {
        guard task.isDateConfirmed, let dueDate = task.dueDate else { return }

        var status = await authorizationStatus()
        if status == .notDetermined {
            _ = await requestAuthorization()
            status = await authorizationStatus()
        }
        guard status == .authorized || status == .provisional else { return }

        await cancelReminders(for: task, modelContext: modelContext)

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
