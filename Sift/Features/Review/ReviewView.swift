import SwiftUI
import SwiftData

struct ReviewView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var environment
    @Environment(SettingsStore.self) private var settings
    @Environment(AppRouter.self) private var router

    @Bindable var draft: DraftItem
    /// Replaces this screen with the given draft's review.
    var onOpenNext: (DraftItem) -> Void
    @Query(sort: \SiftCollection.name, order: .forward) private var collections: [SiftCollection]
    @Query(sort: \DraftItem.createdAt, order: .forward) private var allDrafts: [DraftItem]

    @State private var dateConfirmed = false
    @State private var linkConfirmed = false
    @State private var selectedCollections: Set<String> = []
    @State private var customCollectionName = ""
    @State private var editedDueDate: Date = .now
    @State private var hasDueDate = false
    @State private var officialURLText = ""
    @State private var remindSevenDays = true
    @State private var remindOneDay = true
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var showFullImage = false
    @State private var confirmDelete = false
    @State private var showMoreDetails = false
    /// Decided when the draft loads, so a field never jumps between sections while it is being edited.
    @State private var filledDetails: Set<DetailField> = []
    @State private var showsLinks = false
    /// The suggested category comes first, so the current choice is visible without scrolling the row.
    @State private var orderedCategories = ItemCategory.allCases

    private enum DetailField: String, CaseIterable, Identifiable {
        case organization = "Organization"
        case location = "Location"
        case address = "Address"
        case cost = "Cost"
        case eligibility = "Eligibility"
        case effort = "Effort"

        var id: String { rawValue }

        var keyPath: ReferenceWritableKeyPath<DraftItem, String?> {
            switch self {
            case .organization: return \.organizationName
            case .location: return \.locationName
            case .address: return \.address
            case .cost: return \.costText
            case .eligibility: return \.eligibilityText
            case .effort: return \.estimatedEffortText
            }
        }
    }

    private var siblingDrafts: [DraftItem] {
        allDrafts.filter { $0.sourceItemID == draft.sourceItemID && $0.isPendingReview }
    }

    private var nextDraft: DraftItem? { draft.nextToReview(in: allDrafts) }

    private var progressLabel: String? {
        guard siblingDrafts.count > 1,
              let index = siblingDrafts.firstIndex(where: { $0.id == draft.id }) else { return nil }
        return "Item \(index + 1) of \(siblingDrafts.count)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                if let progressLabel {
                    Text(progressLabel)
                        .font(Theme.Typography.headline)
                        .accessibilityLabel(progressLabel)
                }

                if let errorMessage {
                    ErrorBanner(message: errorMessage, dismiss: { self.errorMessage = nil })
                }

                sourceSection
                basicsSection
                datesSection
                if !filledDetails.isEmpty { detailsSection }
                if showsLinks { linksSection }
                collectionsSection
                moreDetailsSection
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, Theme.Spacing.md)
        }
        .background(Theme.Colors.groupedBackground.ignoresSafeArea())
        .navigationTitle("Review")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Dismiss draft", systemImage: "archivebox") { dismissDraft() }
                    Button("Delete source", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .disabled(isSaving)
                .accessibilityLabel("More actions")
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: Theme.Spacing.sm) {
                Button {
                    Task { await approve(advance: false) }
                } label: {
                    Text("Approve").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isSaving || draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Approve and save")

                Button {
                    Task { await approve(advance: true) }
                } label: {
                    Text("Save & next").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(isSaving || nextDraft == nil)
                .accessibilityLabel("Save and review next")
            }
            .controlSize(.large)
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, Theme.Spacing.sm)
            .frame(maxWidth: .infinity)
            .background(Theme.Colors.groupedBackground)
            .overlay(alignment: .top) { Divider() }
        }
        .deleteSourceConfirmation(isPresented: $confirmDelete) {
            Task { await deleteSource() }
        }
        .sheet(isPresented: $showFullImage) {
            NavigationStack {
                SourceImageViewer(source: draft.sourceItem)
            }
        }
        .onAppear {
            hydrateFromDraft()
        }
    }

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Source")
                .font(Theme.Typography.headline)

            HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                Button {
                    showFullImage = true
                } label: {
                    SourceThumbnailView(source: draft.sourceItem, size: 72)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("View source image")

                VStack(alignment: .leading, spacing: 6) {
                    Text(draft.sourceItem?.sourceType.displayName ?? "Unknown source")
                        .font(Theme.Typography.callout.weight(.medium))
                    if let app = draft.sourceItem?.sourceApplication, !app.isEmpty {
                        Text(app)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !draft.isFromOCROnly { ConfidenceBadge(confidence: draft.confidence) }
                    if draft.sourceItem?.isPossibleDuplicate == true {
                        Text("Possible duplicate")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Colors.warning)
                    }
                }
                Spacer(minLength: 0)
            }
            .siftCardStyle()
        }
    }

    private var basicsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Item")
                .font(Theme.Typography.headline)

            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                TextField("Title", text: $draft.title, axis: .vertical)
                    .font(Theme.Typography.headline)
                    .lineLimit(1...4)

                TextField("Summary", text: Binding(
                    get: { draft.summaryText ?? "" },
                    set: { draft.summaryText = $0.isEmpty ? nil : $0 }
                ), axis: .vertical)
                .font(Theme.Typography.callout)
                .lineLimit(2...6)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Spacing.xs) {
                        ForEach(orderedCategories) { category in
                            Button {
                                draft.category = category
                            } label: {
                                CategoryChip(category: category, isSelected: draft.category == category)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Picker("Priority", selection: Binding(
                    get: { draft.priority },
                    set: { draft.priority = $0 }
                )) {
                    ForEach(Priority.allCases) { priority in
                        Text(priority.displayName).tag(priority)
                    }
                }
                .pickerStyle(.segmented)
            }
            .siftCardStyle()
        }
    }

    private var datesSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Dates")
                .font(Theme.Typography.headline)

            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                Toggle("Has due date", isOn: $hasDueDate)
                    .onChange(of: hasDueDate) { _, enabled in
                        if enabled {
                            if draft.dueDate == nil {
                                draft.dueDate = editedDueDate
                            }
                        } else {
                            draft.dueDate = nil
                            dateConfirmed = false
                        }
                    }

                if hasDueDate {
                    DatePicker(
                        "Due date",
                        selection: $editedDueDate,
                        displayedComponents: [.date]
                    )
                    .onChange(of: editedDueDate) { _, newValue in
                        // Loading the draft also lands here; only a real edit needs confirming again.
                        guard newValue != draft.dueDate else { return }
                        draft.dueDate = newValue
                        dateConfirmed = false
                    }

                    if let dueText = draft.dueDateText, !dueText.isEmpty {
                        Text("Detected: \(dueText)")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }

                    if !draft.isFromOCROnly, let dateConfidence = draft.dateConfidence {
                        ConfidenceBadge(confidence: dateConfidence, label: "Date confidence")
                    }

                    Toggle("Confirm due date", isOn: $dateConfirmed)
                        .tint(Theme.Colors.accent)

                    if dateConfirmed {
                        Toggle("Remind me 7 days before", isOn: $remindSevenDays)
                        Toggle("Remind me 1 day before", isOn: $remindOneDay)
                    } else {
                        Text("Confirm the date to get reminders.")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if draft.category == .event {
                    DatePicker(
                        "Starts",
                        selection: Binding(
                            get: { draft.eventStartDate ?? .now },
                            set: { draft.eventStartDate = $0 }
                        ),
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    DatePicker(
                        "Ends",
                        selection: Binding(
                            get: { draft.eventEndDate ?? (draft.eventStartDate ?? .now).adding(days: 0) },
                            set: { draft.eventEndDate = $0 }
                        ),
                        displayedComponents: [.date, .hourAndMinute]
                    )
                }
            }
            .siftCardStyle()
        }
    }

    private var detailsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Details")
                .font(Theme.Typography.headline)

            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                detailFields(DetailField.allCases.filter(filledDetails.contains))
            }
            .siftCardStyle()
        }
    }

    /// Everything that is usually empty or rarely changed.
    private var moreDetailsSection: some View {
        DisclosureGroup("More details", isExpanded: $showMoreDetails) {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack {
                    Text("Status")
                        .font(Theme.Typography.body)
                    Spacer()
                    Picker("Status", selection: Binding(
                        get: { draft.proposedStatus },
                        set: { draft.proposedStatus = $0 }
                    )) {
                        ForEach([TaskStatus.todo, .inProgress, .waiting, .scheduled, .inbox]) { status in
                            Text(status.displayName).tag(status)
                        }
                    }
                }
                detailFields(DetailField.allCases.filter { !filledDetails.contains($0) })
                if !showsLinks {
                    officialURLField
                    if draft.officialURLString != nil {
                        Toggle("Confirm official link", isOn: $linkConfirmed)
                    }
                }
                evidence
            }
            .padding(.top, Theme.Spacing.sm)
        }
        .font(Theme.Typography.headline)
        .siftCardStyle()
    }

    private func detailFields(_ fields: [DetailField]) -> some View {
        ForEach(fields) { field in
            labeledField(field.rawValue, text: Binding(
                get: { draft[keyPath: field.keyPath] ?? "" },
                set: { draft[keyPath: field.keyPath] = $0.isEmpty ? nil : $0 }
            ))
        }
    }

    private var officialURLField: some View {
        labeledField("Official URL", text: $officialURLText)
            .textInputAutocapitalization(.never)
            .keyboardType(.URL)
            .onChange(of: officialURLText) { _, newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed != (draft.officialURLString ?? "") else { return }
                draft.officialURLString = trimmed.isEmpty ? nil : trimmed
                if !trimmed.isEmpty {
                    draft.officialURLProvenance = draft.officialURLProvenance ?? .userEntered
                }
                linkConfirmed = false
            }
    }

    private var linksSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Links")
                .font(Theme.Typography.headline)

            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                officialURLField

                if let provenance = draft.officialURLProvenance {
                    Text("Provenance: \(provenance.displayName)")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }

                if let original = draft.originalSourceURLString, !original.isEmpty {
                    Link(destination: URL(string: original) ?? URL(string: "https://")!) {
                        Label("Original source", systemImage: "link")
                            .font(Theme.Typography.callout)
                    }
                    .disabled(URL(string: original) == nil)
                }

                if let query = draft.searchQuery, !query.isEmpty {
                    Text("Suggested search: \(query)")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }

                if draft.officialURLString != nil {
                    Toggle("Confirm official link", isOn: $linkConfirmed)
                }
            }
            .siftCardStyle()
        }
    }

    private var collectionsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Collections")
                .font(Theme.Typography.headline)

            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                let suggested = draft.suggestedCollectionNames
                if !suggested.isEmpty {
                    Text("Suggested")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                    FlowCollectionChips(
                        names: suggested,
                        selected: $selectedCollections
                    )
                }

                if !collections.isEmpty {
                    Text("Existing")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                    FlowCollectionChips(
                        names: collections.map(\.name),
                        selected: $selectedCollections
                    )
                }

                HStack {
                    TextField("New collection", text: $customCollectionName)
                    Button("Add") {
                        let name = customCollectionName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else { return }
                        selectedCollections.insert(name)
                        customCollectionName = ""
                    }
                    .disabled(customCollectionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .siftCardStyle()
        }
    }

    @ViewBuilder
    private var evidence: some View {
        if !draft.isFromOCROnly, let reasoning = draft.reasoningSummary, !reasoning.isEmpty {
            evidenceText("Why this was suggested", reasoning)
        }
        if let text = draft.evidenceText, !text.isEmpty {
            evidenceText("Original text", text)
        }
    }

    private func evidenceText(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
            Text(text)
                .font(Theme.Typography.callout)
        }
    }

    private func labeledField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
            TextField(title, text: text)
                .font(Theme.Typography.body)
        }
    }

    private func hydrateFromDraft() {
        hasDueDate = draft.dueDate != nil
        // This picker shows no time, so a new date shouldn't silently pick up the current time.
        editedDueDate = draft.dueDate ?? Date().startOfDay
        dateConfirmed = !draft.requiresDateConfirmation && draft.dueDate != nil
        officialURLText = draft.officialURLString ?? ""
        linkConfirmed = !draft.requiresLinkConfirmation && draft.officialURLString != nil
        filledDetails = Set(DetailField.allCases.filter { draft[keyPath: $0.keyPath]?.isEmpty == false })
        orderedCategories = [draft.category] + ItemCategory.allCases.filter { $0 != draft.category }
        showsLinks = [draft.officialURLString, draft.originalSourceURLString, draft.searchQuery]
            .contains { $0?.isEmpty == false }
        selectedCollections = Set(draft.suggestedCollectionNames)
        remindSevenDays = settings.defaultReminderDays.contains(7)
        remindOneDay = settings.defaultReminderDays.contains(1)
    }

    private func approve(advance: Bool) async {
        isSaving = true
        defer { isSaving = false }
        let next = advance ? nextDraft : nil

        if hasDueDate {
            draft.dueDate = editedDueDate
        } else {
            draft.dueDate = nil
        }

        var days: [Int] = []
        if remindSevenDays { days.append(7) }
        if remindOneDay { days.append(1) }

        let service = ApprovalService(
            notificationService: environment.notificationService,
            settings: settings
        )

        do {
            let task = try await service.approve(
                draft: draft,
                dateConfirmed: dateConfirmed && hasDueDate,
                linkConfirmed: linkConfirmed,
                selectedCollectionNames: Array(selectedCollections),
                remindDays: days,
                modelContext: modelContext
            )
            if let next {
                onOpenNext(next)
            } else {
                router.openTasks(taskID: task.id)
                dismiss()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func dismissDraft() {
        let service = ApprovalService(
            notificationService: environment.notificationService,
            settings: settings
        )
        do {
            try service.dismiss(draft: draft, modelContext: modelContext)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteSource() async {
        guard let source = draft.sourceItem else { return }
        let service = ApprovalService(
            notificationService: environment.notificationService,
            settings: settings
        )
        do {
            try await service.deleteSource(source, modelContext: modelContext, mediaStore: environment.mediaStore)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct FlowCollectionChips: View {
    let names: [String]
    @Binding var selected: Set<String>

    var body: some View {
        FlexibleChipWrap(names: Array(Set(names)).sorted()) { name in
            let isOn = selected.contains(name)
            Button {
                if isOn {
                    selected.remove(name)
                } else {
                    selected.insert(name)
                }
            } label: {
                Text(name)
                    .font(Theme.Typography.caption.weight(.medium))
                    .foregroundStyle(isOn ? Color.white : .primary)
                    .padding(.horizontal, Theme.Spacing.sm)
                    .padding(.vertical, Theme.Spacing.xs)
                    .background(isOn ? Theme.Colors.accent : Theme.Colors.secondaryFill, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(name)
            .accessibilityAddTraits(isOn ? .isSelected : [])
        }
    }
}

/// Simple wrapping layout for collection chips without external dependencies.
private struct FlexibleChipWrap<Content: View>: View {
    let names: [String]
    @ViewBuilder var content: (String) -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: Theme.Spacing.xs) {
                    ForEach(row, id: \.self) { name in
                        content(name)
                    }
                }
            }
        }
    }

    private var rows: [[String]] {
        var result: [[String]] = []
        var current: [String] = []
        for name in names {
            current.append(name)
            if current.count >= 3 {
                result.append(current)
                current = []
            }
        }
        if !current.isEmpty {
            result.append(current)
        }
        return result
    }
}

private struct SourceImageViewer: View {
    let source: SourceItem?
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding()
            } else {
                ProgressView("Loading…")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Colors.groupedBackground.ignoresSafeArea())
        .navigationTitle("Source")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }
            }
        }
        .task {
            image = await environment.fullImage(for: source)
        }
    }
}
