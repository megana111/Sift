import SwiftUI
import SwiftData

struct CollectionDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var collection: SiftCollection

    @State private var searchText = ""
    @State private var sortAlphabetical = false
    @State private var selectedTaskID: UUID?

    private var tasks: [SiftTask] {
        var items = collection.tasks
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            items = items.filter {
                $0.title.localizedCaseInsensitiveContains(query)
                || ($0.summaryText?.localizedCaseInsensitiveContains(query) ?? false)
                || ($0.organizationName?.localizedCaseInsensitiveContains(query) ?? false)
            }
        }
        if sortAlphabetical {
            return items.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
        return items.sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        Group {
            if tasks.isEmpty {
                EmptyStateView(
                    title: "No tasks in this collection",
                    message: "Assign tasks to this collection from Review or Task details.",
                    systemImage: collection.iconName ?? "folder"
                )
            } else {
                List {
                    ForEach(tasks, id: \.id) { task in
                        Button {
                            selectedTaskID = task.id
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(task.title)
                                    .font(Theme.Typography.headline)
                                    .foregroundStyle(.primary)
                                HStack {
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
                        .swipeActions {
                            Button("Remove", role: .destructive) {
                                remove(task)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle(collection.name)
        .searchable(text: $searchText, prompt: "Search in collection")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(sortAlphabetical ? "Recent" : "A–Z") {
                    sortAlphabetical.toggle()
                }
                .accessibilityLabel(sortAlphabetical ? "Sort by recent" : "Sort alphabetically")
            }
        }
        .sheet(isPresented: Binding(
            get: { selectedTaskID != nil },
            set: { if !$0 { selectedTaskID = nil } }
        )) {
            if let id = selectedTaskID, let task = collection.tasks.first(where: { $0.id == id }) {
                NavigationStack { TaskDetailView(task: task) }
            }
        }
    }

    private func remove(_ task: SiftTask) {
        if let membership = collection.memberships.first(where: { $0.taskID == task.id }) {
            modelContext.delete(membership)
            collection.updatedAt = .now
            try? modelContext.save()
        }
    }
}
