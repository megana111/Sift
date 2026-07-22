import SwiftUI
import SwiftData

struct DashboardView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppEnvironment.self) private var environment
    @Environment(AppRouter.self) private var router
    @Environment(SettingsStore.self) private var settings

    @Query(sort: \DraftItem.createdAt, order: .reverse) private var drafts: [DraftItem]
    @Query(sort: \SiftTask.dueDate, order: .forward) private var tasks: [SiftTask]
    @Query(sort: \SourceItem.importedAt, order: .reverse) private var sources: [SourceItem]
    @Query(sort: \SiftCollection.updatedAt, order: .reverse) private var collections: [SiftCollection]

    @State private var showSettings = false
    @State private var showAddMenu = false
    @State private var showImport = false
    @State private var showScan = false
    @State private var showManual = false
    @State private var showPaste = false

    private var needsReviewCount: Int {
        drafts.filter(\.isPendingReview).count
    }

    private var photosReady: Bool {
        environment.hasPhotosAccess
    }

    private var shouldPromptScreenshotImport: Bool {
        photosReady && !settings.hasImportedAccessibleScreenshots && !environment.isImportingScreenshots
    }

    private var dueSoon: [SiftTask] {
        tasks.filter { task in
            guard task.isActive, let due = task.dueDate else { return false }
            let days = due.daysRemainingFromToday
            return days >= 0 && days <= 7
        }
        .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
    }

    private var recentlySaved: [SiftTask] {
        tasks.sorted { $0.createdAt > $1.createdAt }.prefix(5).map { $0 }
    }

    private var queued: Int { sources.filter { $0.processingStatus == .queued }.count }
    private var processing: Int { sources.filter { $0.processingStatus == .processing }.count }
    private var completedSources: Int { sources.filter { $0.processingStatus == .completed || $0.processingStatus == .awaitingReview }.count }
    private var failed: Int { sources.filter { $0.processingStatus == .failed }.count }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    if let message = environment.lastErrorMessage {
                        ErrorBanner(message: message, dismiss: { environment.lastErrorMessage = nil })
                    }

                    if let message = environment.statusBannerMessage {
                        StatusBanner(
                            message: message,
                            actionTitle: needsReviewCount > 0 ? "Open Inbox" : nil,
                            action: needsReviewCount > 0 ? { router.openInboxForReview() } : nil,
                            dismiss: { environment.statusBannerMessage = nil }
                        )
                    }

                    if environment.isImportingScreenshots {
                        screenshotImportProgressCard
                    } else if shouldPromptScreenshotImport {
                        screenshotImportPromptCard
                    }

                    summarySection
                    ProcessingQueueBanner(
                        queued: queued,
                        processing: processing,
                        completed: completedSources,
                        failed: failed,
                        isPaused: environment.isQueuePaused,
                        onPauseResume: {
                            if environment.isQueuePaused {
                                environment.resumeQueue()
                            } else {
                                environment.pauseQueue()
                            }
                        },
                        onRetryFailed: {
                            Task { await environment.retryAllFailed(modelContext: modelContext) }
                        }
                    )
                    upcomingSection
                    quickActionsSection
                    recentCollectionsSection
                }
                .padding(.vertical, Theme.Spacing.md)
                .padding(.horizontal, Theme.Spacing.md)
            }
            .background(Theme.Colors.groupedBackground.ignoresSafeArea())
            .navigationTitle("Sift")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddMenu = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add or import")
                }
            }
            .confirmationDialog("Add to Sift", isPresented: $showAddMenu, titleVisibility: .visible) {
                Button("Import screenshots") { showImport = true }
                Button("Scan new screenshots") { showScan = true }
                Button("Add manually") { showManual = true }
                Button("Paste text or URL") { showPaste = true }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(isPresented: $showSettings) { NavigationStack { SettingsView() } }
            .sheet(isPresented: $showImport) { NavigationStack { ImportScreenshotsView() } }
            .sheet(isPresented: $showScan) { NavigationStack { ScanScreenshotsView() } }
            .sheet(isPresented: $showManual) { NavigationStack { ManualTaskView() } }
            .sheet(isPresented: $showPaste) { NavigationStack { PasteImportView() } }
            .task {
                await environment.refreshKeyStatus()
                if photosReady {
                    await environment.refreshNewScreenshotCount()
                    if settings.autoImportScreenshotsOnAccess, !settings.hasImportedAccessibleScreenshots {
                        await environment.handlePhotosAccessGranted(modelContext: modelContext)
                    }
                }
            }
        }
    }

    private var screenshotImportProgressCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label("Importing screenshots", systemImage: "square.and.arrow.down.on.square")
                .font(Theme.Typography.headline)
            Text("\(environment.screenshotImportCompleted) of \(environment.screenshotImportTotal)")
                .font(Theme.Typography.callout)
                .foregroundStyle(.secondary)
            ProgressView(value: environment.screenshotImportProgress)
            Text("AI drafts appear in Inbox for review — tasks are not created until you approve them.")
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
        }
        .siftCardStyle()
    }

    private var screenshotImportPromptCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label("Screenshots ready to import", systemImage: "photo.on.rectangle")
                .font(Theme.Typography.headline)
            Text("Photos access is on, but Sift has not imported your allowed screenshots yet.")
                .font(Theme.Typography.callout)
                .foregroundStyle(.secondary)
            Button("Import accessible screenshots") {
                Task {
                    do {
                        let imported = try await environment.importAccessibleScreenshots(modelContext: modelContext)
                        if imported > 0 {
                            environment.statusBannerMessage = "Imported \(imported) screenshots. Open Inbox to review AI drafts."
                        } else {
                            environment.statusBannerMessage = "No screenshots found in your allowed Photos selection."
                        }
                    } catch {
                        environment.lastErrorMessage = error.localizedDescription
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel("Import accessible screenshots")
        }
        .siftCardStyle()
    }

    private var summarySection: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: Theme.Spacing.sm) {
            Button {
                router.openInboxForReview()
            } label: {
                SummaryCard(title: "Needs review", value: "\(needsReviewCount)", systemImage: "tray.full", tint: .orange)
            }
            .buttonStyle(.plain)

            Button {
                router.openToday()
            } label: {
                SummaryCard(title: "Due soon", value: "\(dueSoon.count)", systemImage: "calendar", tint: .blue)
            }
            .buttonStyle(.plain)

            Button {
                showScan = true
            } label: {
                SummaryCard(
                    title: "New screenshots",
                    value: "\(environment.newScreenshotCount)",
                    systemImage: "camera.viewfinder",
                    tint: .teal
                )
            }
            .buttonStyle(.plain)

            SummaryCard(
                title: "Recently saved",
                value: "\(recentlySaved.count)",
                systemImage: "clock",
                tint: .secondary
            )
        }
    }

    private var upcomingSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Upcoming deadlines")
                .font(Theme.Typography.headline)

            if dueSoon.isEmpty {
                Text("No upcoming deadlines yet.")
                    .font(Theme.Typography.callout)
                    .foregroundStyle(.secondary)
                    .siftCardStyle()
            } else {
                ForEach(Array(dueSoon.prefix(5)), id: \.id) { task in
                    Button {
                        router.openTasks(taskID: task.id)
                    } label: {
                        HStack(spacing: Theme.Spacing.sm) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(task.title)
                                    .font(Theme.Typography.headline)
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                HStack(spacing: Theme.Spacing.xs) {
                                    CategoryChip(category: task.category)
                                    if let due = task.dueDate {
                                        Text(daysLabel(for: due))
                                            .font(Theme.Typography.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            Spacer()
                            PriorityBadge(priority: task.priority)
                        }
                        .siftCardStyle()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(task.title), \(task.category.displayName)")
                }
            }
        }
    }

    private var quickActionsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Quick actions")
                .font(Theme.Typography.headline)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: Theme.Spacing.sm) {
                quickAction("Import screenshots", "photo.on.rectangle") { showImport = true }
                quickAction("Scan new screenshots", "camera.viewfinder") { showScan = true }
                quickAction("Add manually", "square.and.pencil") { showManual = true }
                quickAction("Paste text or URL", "doc.on.clipboard") { showPaste = true }
            }
        }
    }

    private var recentCollectionsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Recent collections")
                .font(Theme.Typography.headline)

            if collections.isEmpty {
                Text("Create a collection to group related tasks.")
                    .font(Theme.Typography.callout)
                    .foregroundStyle(.secondary)
                    .siftCardStyle()
            } else {
                ForEach(collections.prefix(4), id: \.id) { collection in
                    Button {
                        router.openCollection(collectionID: collection.id)
                    } label: {
                        HStack {
                            Image(systemName: collection.iconName ?? "folder.fill")
                                .foregroundStyle(Theme.Colors.accent)
                            Text(collection.name)
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("\(collection.taskCount)")
                                .foregroundStyle(.secondary)
                        }
                        .siftCardStyle()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(collection.name), \(collection.taskCount) tasks")
                }
            }
        }
    }

    private func quickAction(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(Theme.Typography.callout.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .padding(.horizontal, Theme.Spacing.md)
                .background(Theme.Colors.cardBackground, in: RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func daysLabel(for date: Date) -> String {
        let days = date.daysRemainingFromToday
        switch days {
        case 0: return "Due today"
        case 1: return "Due tomorrow"
        case ..<0: return "Overdue"
        default: return "\(days) days left"
        }
    }
}
