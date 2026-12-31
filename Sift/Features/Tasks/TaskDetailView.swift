import SwiftUI
import SwiftData

struct TaskDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var environment

    @Bindable var task: SiftTask
    @Query(sort: \SiftCollection.name) private var collections: [SiftCollection]
    @Query private var sources: [SourceItem]

    @State private var showSource = false
    @State private var remindSeven = true
    @State private var remindOne = true
    @State private var openedTitle: String?
    @State private var confirmDelete = false
    @State private var isDeleting = false

    private var source: SourceItem? {
        guard let id = task.sourceItemID else { return nil }
        return sources.first { $0.id == id }
    }

    var body: some View {
        Form {
            Section("Details") {
                TextField("Title", text: $task.title)
                TextField("Summary", text: Binding(
                    get: { task.summaryText ?? "" },
                    set: { task.summaryText = $0.isEmpty ? nil : $0 }
                ), axis: .vertical)
                Picker("Category", selection: Binding(
                    get: { task.category },
                    set: { task.category = $0 }
                )) {
                    ForEach(ItemCategory.allCases) { Text($0.displayName).tag($0) }
                }
                Picker("Status", selection: Binding(
                    get: { task.status },
                    set: { task.updateStatus($0) }
                )) {
                    ForEach(TaskStatus.allCases) { Text($0.displayName).tag($0) }
                }
                Picker("Priority", selection: Binding(
                    get: { task.priority },
                    set: { task.priority = $0 }
                )) {
                    ForEach(Priority.allCases) { Text($0.displayName).tag($0) }
                }
            }

            Section("Schedule") {
                Toggle("Has due date", isOn: Binding(
                    get: { task.dueDate != nil },
                    set: { task.dueDate = $0 ? (task.dueDate ?? .now) : nil }
                ))
                if task.dueDate != nil {
                    DatePicker("Due date", selection: Binding(
                        get: { task.dueDate ?? .now },
                        set: { task.dueDate = $0 }
                    ), displayedComponents: [.date, .hourAndMinute])
                    Toggle("Date confirmed", isOn: $task.isDateConfirmed)
                }
            }

            Section("Context") {
                TextField("Organization", text: optionalBinding(\.organizationName))
                TextField("Location", text: optionalBinding(\.locationName))
                TextField("Address", text: optionalBinding(\.address))
                TextField("Cost", text: optionalBinding(\.costText))
                TextField("Eligibility", text: optionalBinding(\.eligibilityText))
                TextField("Notes", text: optionalBinding(\.userNotes), axis: .vertical)
            }

            Section("Links") {
                TextField("Official URL", text: optionalBinding(\.officialURLString))
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                Toggle("Link confirmed", isOn: $task.isLinkConfirmed)
                if let url = task.officialURL {
                    Link("Open official URL", destination: url)
                }
                if let url = task.originalSourceURL {
                    Link("Open original source", destination: url)
                }
            }

            Section("Reminders") {
                Toggle("7 days before", isOn: $remindSeven)
                Toggle("1 day before", isOn: $remindOne)
                Button("Update reminders") { syncReminders() }
                .accessibilityLabel("Update reminders")
                ForEach(task.reminders, id: \.id) { reminder in
                    LabeledContent(reminder.reminderType.displayName, value: DateFormatter.siftMediumDateTime.string(from: reminder.scheduledDate))
                }
            }

            Section("Collections") {
                ForEach(collections, id: \.id) { collection in
                    Toggle(isOn: Binding(
                        get: { task.memberships.contains { $0.collectionID == collection.id } },
                        set: { enabled in
                            toggleMembership(collection: collection, enabled: enabled)
                        }
                    )) {
                        Label(collection.name, systemImage: collection.iconName ?? "folder")
                    }
                }
            }

            if source != nil {
                Section("Source") {
                    Button("View source") { showSource = true }
                        .accessibilityLabel("View original source")
                }
            }

            Section {
                Button("Delete task", role: .destructive) { confirmDelete = true }
                    .deleteTaskConfirmation(title: task.title, isPresented: $confirmDelete) {
                        // Deleted in onDisappear, once this screen no longer shows the task.
                        isDeleting = true
                        dismiss()
                    }
            }
        }
        .navigationTitle("Task")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    task.updatedAt = .now
                    try? modelContext.save()
                    dismiss()
                }
            }
        }
        .sheet(isPresented: $showSource) {
            if let source {
                NavigationStack {
                    SourcePreviewSheet(source: source)
                }
            }
        }
        .onChange(of: task.status) { syncReminders() }
        .onChange(of: task.dueDate) { syncReminders() }
        .onChange(of: task.isDateConfirmed) { syncReminders() }
        .onAppear {
            openedTitle = task.title
            remindSeven = task.reminders.contains { $0.reminderType == .sevenDaysBefore } || environment.settings.defaultReminderDays.contains(7)
            remindOne = task.reminders.contains { $0.reminderType == .oneDayBefore } || environment.settings.defaultReminderDays.contains(1)
        }
        .onDisappear {
            if isDeleting {
                environment.deleteTask(task, modelContext: modelContext)
                return
            }
            task.updatedAt = .now
            try? modelContext.save()
            // Notifications include the title; sync once here rather than on every keystroke.
            if let openedTitle, openedTitle != task.title { syncReminders() }
        }
    }

    private func optionalBinding(_ keyPath: ReferenceWritableKeyPath<SiftTask, String?>) -> Binding<String> {
        Binding(
            get: { task[keyPath: keyPath] ?? "" },
            set: { task[keyPath: keyPath] = $0.isEmpty ? nil : $0 }
        )
    }

    private func toggleMembership(collection: SiftCollection, enabled: Bool) {
        if enabled {
            guard !task.memberships.contains(where: { $0.collectionID == collection.id }) else { return }
            modelContext.insert(CollectionMembership(task: task, collection: collection))
            collection.updatedAt = .now
        } else if let membership = task.memberships.first(where: { $0.collectionID == collection.id }) {
            modelContext.delete(membership)
            collection.updatedAt = .now
        }
        try? modelContext.save()
    }

    private func syncReminders() {
        var days: [Int] = []
        if remindSeven { days.append(7) }
        if remindOne { days.append(1) }
        environment.notificationService.syncReminders(for: task, daysBefore: days, modelContext: modelContext)
    }
}

extension View {
    func deleteTaskConfirmation(
        title: String,
        isPresented: Binding<Bool>,
        onDelete: @escaping () -> Void
    ) -> some View {
        alert("Delete “\(title)”?", isPresented: isPresented) {
            Button("Delete permanently", role: .destructive, action: onDelete)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This also deletes its reminders and Sift's copy of what it was imported from, unless another item uses it. Your Photos library isn't changed. This can't be undone.")
        }
    }
}

private struct SourcePreviewSheet: View {
    let source: SourceItem
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var environment
    @State private var image: UIImage?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.lg))
                        .accessibilityLabel("Source image")
                }
                LabeledContent("Type", value: source.sourceType.displayName)
                if let text = source.extractedOCRText ?? source.originalText {
                    Text(text)
                        .font(Theme.Typography.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .navigationTitle("Source")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }
            }
        }
        .task { image = await environment.fullImage(for: source) }
    }
}
