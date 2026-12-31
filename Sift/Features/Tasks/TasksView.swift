import SwiftUI
import SwiftData

struct TasksView: View {
    enum SortOption: String, CaseIterable, Identifiable {
        case dueDate = "Due date"
        case recentlyAdded = "Recently added"
        case recentlyUpdated = "Recently updated"
        case priority = "Priority"
        case alphabetical = "Alphabetical"
        var id: String { rawValue }
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(AppEnvironment.self) private var environment
    @Environment(AppRouter.self) private var router

    @Query(sort: \SiftTask.updatedAt, order: .reverse) private var tasks: [SiftTask]
    @Query(sort: \SiftCollection.name) private var collections: [SiftCollection]

    @State private var searchText = ""
    @State private var taskToDelete: SiftTask?
    @State private var sortOption: SortOption = .dueDate
    @State private var filterCategory: ItemCategory?
    @State private var filterStatus: TaskStatus?
    @State private var filterPriority: Priority?
    @State private var onlyWithLink = false
    @State private var needsDateConfirmation = false
    @State private var needsLinkConfirmation = false
    @State private var filterCollectionID: UUID?
    @State private var selectedTaskID: UUID?

    private var filtered: [SiftTask] {
        var result = tasks
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            result = result.filter { task in
                [
                    task.title,
                    task.summaryText,
                    task.organizationName,
                    task.locationName,
                    task.eligibilityText,
                    task.userNotes,
                    task.officialURLString,
                    task.originalSourceURLString
                ]
                .compactMap { $0 }
                .joined(separator: " ")
                .localizedCaseInsensitiveContains(query)
            }
        }
        if let filterCategory { result = result.filter { $0.category == filterCategory } }
        if let filterStatus { result = result.filter { $0.status == filterStatus } }
        if let filterPriority { result = result.filter { $0.priority == filterPriority } }
        if onlyWithLink { result = result.filter { $0.officialURLString?.isEmpty == false } }
        if needsDateConfirmation { result = result.filter { $0.dueDate != nil && !$0.isDateConfirmed } }
        if needsLinkConfirmation { result = result.filter { $0.officialURLString != nil && !$0.isLinkConfirmed } }
        if let filterCollectionID {
            result = result.filter { task in
                task.memberships.contains { $0.collectionID == filterCollectionID }
            }
        }

        switch sortOption {
        case .dueDate:
            return result.sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
        case .recentlyAdded:
            return result.sorted { $0.createdAt > $1.createdAt }
        case .recentlyUpdated:
            return result.sorted { $0.updatedAt > $1.updatedAt }
        case .priority:
            return result.sorted { $0.priority.sortOrder > $1.priority.sortOrder }
        case .alphabetical:
            return result.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if filtered.isEmpty {
                    EmptyStateView(
                        title: "No tasks yet",
                        message: "Approve drafts from Inbox or add a task manually.",
                        systemImage: "checklist",
                        actionTitle: "Open Inbox",
                        action: { router.openInboxForReview() }
                    )
                } else {
                    List {
                        ForEach(filtered, id: \.id) { task in
                            Button {
                                selectedTaskID = task.id
                            } label: {
                                TaskRow(task: task)
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .leading) {
                                Button {
                                    complete(task)
                                } label: {
                                    Label("Complete", systemImage: "checkmark")
                                }
                                .tint(.green)
                            }
                            .swipeActions(edge: .trailing) {
                                Button {
                                    archive(task)
                                } label: {
                                    Label("Archive", systemImage: "archivebox")
                                }
                                .tint(.gray)
                                Button {
                                    taskToDelete = task
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                .tint(.red)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .deleteTaskConfirmation(title: taskToDelete?.title ?? "task", isPresented: Binding(
                get: { taskToDelete != nil },
                set: { if !$0 { taskToDelete = nil } }
            )) { [taskToDelete] in
                if let taskToDelete { environment.deleteTask(taskToDelete, modelContext: modelContext) }
            }
            .navigationTitle("Tasks")
            .searchable(text: $searchText, prompt: "Search tasks")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sortOption) {
                            ForEach(SortOption.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                        Divider()
                        filterMenu
                    } label: {
                        Label("Filter", systemImage: "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel("Filter and sort")
                }
            }
            .sheet(isPresented: Binding(
                get: { selectedTaskID != nil },
                set: { if !$0 { selectedTaskID = nil } }
            )) {
                if let id = selectedTaskID, let task = tasks.first(where: { $0.id == id }) {
                    NavigationStack { TaskDetailView(task: task) }
                }
            }
            .onAppear {
                if let id = router.taskToOpen {
                    selectedTaskID = id
                    router.taskToOpen = nil
                }
            }
            .onChange(of: router.taskToOpen) { _, id in
                guard let id else { return }
                selectedTaskID = id
                router.taskToOpen = nil
            }
        }
    }

    @ViewBuilder
    private var filterMenu: some View {
        Menu("Category") {
            Button("Any") { filterCategory = nil }
            ForEach(ItemCategory.allCases) { category in
                Button(category.displayName) { filterCategory = category }
            }
        }
        Menu("Status") {
            Button("Any") { filterStatus = nil }
            ForEach(TaskStatus.allCases) { status in
                Button(status.displayName) { filterStatus = status }
            }
        }
        Menu("Priority") {
            Button("Any") { filterPriority = nil }
            ForEach(Priority.allCases) { priority in
                Button(priority.displayName) { filterPriority = priority }
            }
        }
        Menu("Collection") {
            Button("Any") { filterCollectionID = nil }
            ForEach(collections, id: \.id) { collection in
                Button(collection.name) { filterCollectionID = collection.id }
            }
        }
        Toggle("Has official link", isOn: $onlyWithLink)
        Toggle("Needs date confirmation", isOn: $needsDateConfirmation)
        Toggle("Needs link confirmation", isOn: $needsLinkConfirmation)
        Button("Clear filters") {
            filterCategory = nil
            filterStatus = nil
            filterPriority = nil
            filterCollectionID = nil
            onlyWithLink = false
            needsDateConfirmation = false
            needsLinkConfirmation = false
        }
    }

    private func complete(_ task: SiftTask) {
        setStatus(.completed, for: task)
    }

    private func archive(_ task: SiftTask) {
        setStatus(.archived, for: task)
    }

    private func setStatus(_ status: TaskStatus, for task: SiftTask) {
        task.updateStatus(status)
        try? modelContext.save()
        environment.notificationService.syncReminders(
            for: task,
            daysBefore: environment.settings.defaultReminderDays,
            modelContext: modelContext
        )
    }
}

private struct TaskRow: View {
    let task: SiftTask

    var body: some View {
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
                Text(task.status.displayName)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                if let due = task.dueDate {
                    Text(DateFormatter.siftMedium.string(from: due))
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(task.title), \(task.category.displayName), \(task.status.displayName)")
    }
}
