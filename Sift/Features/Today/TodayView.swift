import SwiftUI
import SwiftData
import UIKit

struct TodayView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppEnvironment.self) private var environment
    @Environment(AppRouter.self) private var router

    @Query(sort: \SiftTask.dueDate, order: .forward) private var tasks: [SiftTask]

    @State private var editingTaskID: UUID?
    @State private var detailTaskID: UUID?

    private var active: [SiftTask] { tasks.filter(\.isActive) }

    private var dueToday: [SiftTask] {
        active.filter { $0.dueDate?.isToday == true }
    }

    private var dueThisWeek: [SiftTask] {
        active.filter { task in
            guard let due = task.dueDate, !due.isToday else { return false }
            let days = due.daysRemainingFromToday
            return days > 0 && days <= 7
        }
    }

    private var upcomingEvents: [SiftTask] {
        active.filter { task in
            guard task.category == .event, let start = task.eventStartDate else { return false }
            return start >= Date().startOfDay
        }
        .sorted { ($0.eventStartDate ?? .distantFuture) < ($1.eventStartDate ?? .distantFuture) }
    }

    private var overdue: [SiftTask] {
        active.filter { ($0.dueDate?.daysRemainingFromToday ?? 0) < 0 }
    }

    private var recentlyAdded: [SiftTask] {
        Array(active.sorted { $0.createdAt > $1.createdAt }.prefix(8))
    }

    private var unconfirmed: [SiftTask] {
        active.filter { $0.dueDate != nil && !$0.isDateConfirmed }
    }

    var body: some View {
        NavigationStack {
            Group {
                if active.isEmpty {
                    EmptyStateView(
                        title: "Nothing due today",
                        message: "Approved tasks with deadlines, events, and recent items will appear here.",
                        systemImage: "sun.max",
                        actionTitle: "Go to Inbox",
                        action: { router.openInboxForReview() }
                    )
                } else {
                    List {
                        section("Due today", dueToday)
                        section("Due this week", dueThisWeek)
                        section("Upcoming events", upcomingEvents)
                        section("Overdue", overdue)
                        section("Recently added", recentlyAdded)
                        section("Unconfirmed deadlines", unconfirmed)
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Today")
            .sheet(isPresented: Binding(
                get: { detailTaskID != nil },
                set: { if !$0 { detailTaskID = nil } }
            )) {
                if let id = detailTaskID, let task = tasks.first(where: { $0.id == id }) {
                    NavigationStack { TaskDetailView(task: task) }
                }
            }
            .sheet(isPresented: Binding(
                get: { editingTaskID != nil },
                set: { if !$0 { editingTaskID = nil } }
            )) {
                if let id = editingTaskID, let task = tasks.first(where: { $0.id == id }) {
                    NavigationStack {
                        EditDateSheet(task: task) {
                            editingTaskID = nil
                        }
                    }
                    .presentationDetents([.medium])
                }
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [SiftTask]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items, id: \.id) { task in
                    TodayTaskRow(
                        task: task,
                        onComplete: { complete(task) },
                        onSnooze: { snooze(task) },
                        onEditDate: { editingTaskID = task.id },
                        onOpen: { detailTaskID = task.id },
                        onOpenLink: { openLink(task) }
                    )
                }
            }
        }
    }

    private func complete(_ task: SiftTask) {
        task.updateStatus(.completed)
        try? modelContext.save()
        syncReminders(for: task)
    }

    private func snooze(_ task: SiftTask) {
        guard let due = task.dueDate else { return }
        task.dueDate = due.adding(days: 1)
        task.updatedAt = .now
        try? modelContext.save()
        syncReminders(for: task)
    }

    private func syncReminders(for task: SiftTask) {
        environment.notificationService.syncReminders(
            for: task,
            daysBefore: environment.settings.defaultReminderDays,
            modelContext: modelContext
        )
    }

    private func openLink(_ task: SiftTask) {
        if let url = task.officialURL ?? task.originalSourceURL {
            UIApplication.shared.open(url)
        }
    }
}

private struct TodayTaskRow: View {
    let task: SiftTask
    var onComplete: () -> Void
    var onSnooze: () -> Void
    var onEditDate: () -> Void
    var onOpen: () -> Void
    var onOpenLink: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(task.title)
                        .font(Theme.Typography.headline)
                        .foregroundStyle(.primary)
                    Spacer()
                    PriorityBadge(priority: task.priority)
                }
                HStack(spacing: Theme.Spacing.xs) {
                    CategoryChip(category: task.category)
                    if let due = task.dueDate {
                        Text(DateFormatter.siftMedium.string(from: due))
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .leading) {
            Button("Complete", action: onComplete)
                .tint(.green)
                .accessibilityLabel("Mark complete")
        }
        .swipeActions(edge: .trailing) {
            Button("Snooze", action: onSnooze)
                .tint(.orange)
            Button("Date", action: onEditDate)
                .tint(.blue)
            if task.officialURL != nil || task.originalSourceURL != nil {
                Button("Link", action: onOpenLink)
                    .tint(.teal)
            }
        }
        .contextMenu {
            Button("Mark complete", action: onComplete)
            Button("Snooze 1 day", action: onSnooze)
            Button("Edit date", action: onEditDate)
            if task.officialURL != nil || task.originalSourceURL != nil {
                Button("Open link", action: onOpenLink)
            }
        }
        .accessibilityLabel(task.title)
    }
}

private struct EditDateSheet: View {
    let task: SiftTask
    var onDone: () -> Void
    @Environment(\.modelContext) private var modelContext
    @Environment(AppEnvironment.self) private var environment
    @State private var date: Date = .now
    @State private var isDateConfirmed = false

    var body: some View {
        Form {
            DatePicker("Due date", selection: $date, displayedComponents: [.date, .hourAndMinute])
            Toggle("Date confirmed", isOn: $isDateConfirmed)
        }
        .navigationTitle("Edit date")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", action: onDone)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    task.dueDate = date
                    task.isDateConfirmed = isDateConfirmed
                    task.updatedAt = .now
                    try? modelContext.save()
                    environment.notificationService.syncReminders(
                        for: task,
                        daysBefore: environment.settings.defaultReminderDays,
                        modelContext: modelContext
                    )
                    onDone()
                }
            }
        }
        .onAppear {
            date = task.dueDate ?? .now
            isDateConfirmed = task.isDateConfirmed
        }
    }
}
