import Testing
import Foundation
import SwiftData
import UserNotifications
@testable import Sift

struct DeviceTimeZoneTests {
    @Test func processingInputDefaultsToDeviceTimeZone() {
        #expect(ProcessingInput(ocrText: "", sourceType: .sharedText).timezone == .current)
    }

    @Test func dateOnlyStringsMeanMidnightOnThisDevice() throws {
        let date = try #require(DateFormatters.parseFlexibleISO("2027-01-20"))
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        #expect(parts == DateComponents(year: 2027, month: 1, day: 20, hour: 0, minute: 0))
    }

    /// 11 PM is already the next day further east, so the zone decides which day "tomorrow" is.
    @Test(arguments: ["America/New_York", "America/Los_Angeles", "Asia/Tokyo", "Europe/London"])
    func tomorrowIsMidnightInTheGivenZone(identifier: String) async throws {
        let zone = try #require(TimeZone(identifier: identifier))
        let calendar = DateFormatters.calendar(in: zone)
        let now = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 23)))
        let due = try await dueDate(for: "Return books tomorrow", now: now, zone: zone)
        #expect(due == calendar.date(from: DateComponents(year: 2027, month: 1, day: 6)))
    }

    @Test func tonightKeepsItsEveningTime() async throws {
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        let calendar = DateFormatters.calendar(in: zone)
        let now = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 9)))
        let due = try await dueDate(for: "Book club tonight", now: now, zone: zone)
        #expect(due == calendar.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 20)))
    }

    private func dueDate(for text: String, now: Date, zone: TimeZone) async throws -> Date? {
        let input = ProcessingInput(ocrText: text, sourceType: .sharedText, timezone: zone, currentDate: now)
        let response = try await OCROnlyProcessingService().analyze(input: input)
        return response.items.first?.dueDate.flatMap(DateFormatters.parseFlexibleISO)
    }
}

@MainActor
final class FakeCenter: ReminderNotificationCenter {
    var pending: [String: UNNotificationRequest] = [:]
    func currentAuthorizationStatus() async -> UNAuthorizationStatus { await Task.yield(); return .authorized }
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool { true }
    func add(_ request: UNNotificationRequest) async throws {
        await Task.yield()
        pending[request.identifier] = request
    }
    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        identifiers.forEach { pending[$0] = nil }
    }
    func removeAllPendingNotificationRequests() { pending = [:] }
}

@MainActor
struct ReminderSyncTests {
    private let center = FakeCenter()
    private let service: NotificationService
    private let container: ModelContainer
    private let task: SiftTask
    private var context: ModelContext { container.mainContext }

    init() async throws {
        service = NotificationService(center: center)
        container = try ModelContainer(
            for: SourceItem.self, DraftItem.self, SiftTask.self, SiftCollection.self,
            CollectionMembership.self, ReminderRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        task = SiftTask(title: "Return books", dueDate: Date().adding(days: 20), isDateConfirmed: true)
        container.mainContext.insert(task)
        await sync()
    }

    private func sync(_ days: [Int] = [7, 1]) async {
        await service.syncReminders(for: task, daysBefore: days, modelContext: context).value
    }

    private func recordCount() throws -> Int { try context.fetchCount(FetchDescriptor<ReminderRecord>()) }

    @Test func activeConfirmedTaskGetsReminders() throws {
        #expect(center.pending.count == 2)
        #expect(try recordCount() == 2)
    }

    @Test(arguments: [TaskStatus.completed, .archived, .expired])
    func finishedTasksLoseReminders(status: TaskStatus) async throws {
        task.updateStatus(status)
        await sync()
        #expect(center.pending.isEmpty)
        #expect(try recordCount() == 0)
    }

    @Test func reopeningRestoresRemindersAndClearsCompletionDate() async {
        task.updateStatus(.completed)
        #expect(task.completedAt != nil)
        await sync()
        task.updateStatus(.todo)
        #expect(task.completedAt == nil)
        await sync()
        #expect(center.pending.count == 2)
    }

    @Test func removingOrUnconfirmingDateRemovesReminders() async {
        task.isDateConfirmed = false
        await sync()
        #expect(center.pending.isEmpty)
        task.isDateConfirmed = true
        await sync()
        #expect(center.pending.count == 2)
        task.dueDate = nil
        await sync()
        #expect(center.pending.isEmpty)
    }

    @Test func turningBothRemindersOffRemovesThem() async {
        await sync([])
        #expect(center.pending.isEmpty)
    }

    @Test func rapidDateEditsEndOnTheLastDate() async throws {
        for days in [30, 40, 50] {
            task.dueDate = Date().adding(days: days)
            service.syncReminders(for: task, daysBefore: [7, 1], modelContext: context)
        }
        await sync()
        #expect(center.pending.count == 2)
        #expect(try recordCount() == 2)
        let request = try #require(center.pending[NotificationService.stableIdentifier(taskID: task.id, daysBefore: 1)])
        let trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)
        let expected = Calendar.current.dateComponents([.year, .month, .day], from: Date().adding(days: 49))
        #expect(trigger.dateComponents.year == expected.year)
        #expect(trigger.dateComponents.month == expected.month)
        #expect(trigger.dateComponents.day == expected.day)
    }

    @Test func datesWithoutATimeRemindAtNine() throws {
        let calendar = DateFormatters.calendar(in: try #require(TimeZone(identifier: "America/New_York")))
        func date(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour, minute: minute))!
        }
        func reminder(_ due: Date, _ days: Int) -> Date? {
            NotificationService.reminderDate(dueDate: due, daysBefore: days, calendar: calendar)
        }
        #expect(reminder(date(1, 20), 1) == date(1, 19, 9))
        #expect(reminder(date(1, 20), 7) == date(1, 13, 9))
        #expect(reminder(date(1, 20, 17, 30), 1) == date(1, 19, 17, 30))
        // Across the spring clock change on March 14.
        #expect(reminder(date(3, 15), 1) == date(3, 14, 9))
    }

    @Test func turningOffDefaultRemindersSurvivesRelaunch() throws {
        let suite = "sift.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        SettingsStore(defaults: defaults).defaultReminderDays = []
        #expect(SettingsStore(defaults: defaults).defaultReminderDays.isEmpty)
    }
}
