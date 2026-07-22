import SwiftUI
import SwiftData

struct ManualTaskView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var environment
    @Environment(SettingsStore.self) private var settings
    @Environment(AppRouter.self) private var router

    @Query(sort: \SiftCollection.name) private var collections: [SiftCollection]

    @State private var title = ""
    @State private var summary = ""
    @State private var category: ItemCategory = .task
    @State private var priority: Priority = .medium
    @State private var hasDueDate = false
    @State private var dueDate = Date().adding(days: 7)
    @State private var confirmDate = true
    @State private var hasEventDate = false
    @State private var eventDate = Date()
    @State private var urlString = ""
    @State private var notes = ""
    @State private var selectedCollectionID: UUID?
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            if let errorMessage {
                Section {
                    ErrorBanner(message: errorMessage, dismiss: { self.errorMessage = nil })
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }

            Section("Task") {
                TextField("Title", text: $title)
                    .accessibilityLabel("Title")
                TextField("Summary", text: $summary, axis: .vertical)
                Picker("Category", selection: $category) {
                    ForEach(ItemCategory.allCases) { Text($0.displayName).tag($0) }
                }
                Picker("Priority", selection: $priority) {
                    ForEach(Priority.allCases) { Text($0.displayName).tag($0) }
                }
            }

            Section("Dates") {
                Toggle("Due date", isOn: $hasDueDate)
                if hasDueDate {
                    DatePicker("Due", selection: $dueDate, displayedComponents: [.date, .hourAndMinute])
                    Toggle("Confirm date & remind me", isOn: $confirmDate)
                }
                Toggle("Event date", isOn: $hasEventDate)
                if hasEventDate {
                    DatePicker("Event", selection: $eventDate, displayedComponents: [.date, .hourAndMinute])
                }
            }

            Section("More") {
                TextField("URL", text: $urlString)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                TextField("Notes", text: $notes, axis: .vertical)
                if !collections.isEmpty {
                    Picker("Collection", selection: $selectedCollectionID) {
                        Text("None").tag(Optional<UUID>.none)
                        ForEach(collections, id: \.id) { collection in
                            Text(collection.name).tag(Optional(collection.id))
                        }
                    }
                }
            }
        }
        .navigationTitle("Add manually")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    Task { await save() }
                }
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                .accessibilityLabel("Save manual task")
            }
        }
    }

    private func save() async {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isSaving = true
        defer { isSaving = false }

        let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        let task = SiftTask(
            title: trimmed,
            summaryText: summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : summary,
            category: category,
            status: .todo,
            priority: priority,
            dueDate: hasDueDate ? dueDate : nil,
            eventStartDate: hasEventDate ? eventDate : nil,
            officialURLString: trimmedURL.isEmpty ? nil : trimmedURL,
            officialURLProvenance: trimmedURL.isEmpty ? nil : .userEntered,
            userNotes: notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes,
            isDateConfirmed: hasDueDate && confirmDate,
            isLinkConfirmed: !trimmedURL.isEmpty
        )
        modelContext.insert(task)

        if let selectedCollectionID,
           let collection = collections.first(where: { $0.id == selectedCollectionID }) {
            modelContext.insert(CollectionMembership(task: task, collection: collection))
            collection.updatedAt = .now
        }

        do {
            if task.isDateConfirmed, task.dueDate != nil {
                try await environment.notificationService.scheduleReminders(
                    for: task,
                    daysBefore: settings.defaultReminderDays,
                    modelContext: modelContext
                )
            }
            try modelContext.save()
            router.openTasks(taskID: task.id)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
